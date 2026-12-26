/* SPDX-License-Identifier: GPL-2.0-only
 * Vulkan path: linear image exported as dma-buf -> one render pass -> mapped memory and dma-buf compared.
 */
#include <string.h>
#include <unistd.h>
#include <vulkan/vulkan.h>
#include "gputri.h"
#include "tri_vert.h"
#include "tri_frag.h"

#define FORMAT VK_FORMAT_B8G8R8A8_UNORM
#define FENCE_TIMEOUT_NS 5000000000ull
#define MAX_DEVICES 8
#define MAX_EXTENSIONS 512

#define VK(call) \
    do { \
        VkResult vk_result = (call); \
        if (vk_result != VK_SUCCESS) { \
            FAIL("vk_call", "%s = %d", #call, vk_result); \
            return RESULT_FAIL; \
        } \
    } while (0)

static struct vk_state {
    VkInstance instance;
    VkPhysicalDevice physical;
    VkDevice device;
    VkQueue queue;
    uint32_t family;
    int can_export;
    VkImage image;
    VkDeviceMemory memory;
    VkImageView view;
    VkRenderPass pass;
    VkFramebuffer framebuffer;
    VkPipelineLayout layout;
    VkPipeline pipeline;
    VkCommandPool pool;
    VkCommandBuffer commands;
} vk;

static int create_instance(void)
{
    VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_2 };
    VkInstanceCreateInfo info = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app };

    return vkCreateInstance(&info, NULL, &vk.instance) == VK_SUCCESS ? 0 : -1;
}

/* The first real GPU; a CPU device only when the caller accepts software. */
static int pick_device(int allow_software)
{
    VkPhysicalDevice devices[MAX_DEVICES];
    uint32_t count = MAX_DEVICES;
    int software = -1;

    if (vkEnumeratePhysicalDevices(vk.instance, &count, devices) < 0 || count == 0) {
        FAIL("vk_device", "no Vulkan physical device");
        return RESULT_NO_DEVICE;
    }
    for (uint32_t i = 0; i < count; i++) {
        VkPhysicalDeviceDriverProperties driver = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES };
        VkPhysicalDeviceProperties2 p = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &driver };

        vkGetPhysicalDeviceProperties2(devices[i], &p);
        PASS("vk_device", "%s driver=%s %s id=%04x:%04x", p.properties.deviceName, driver.driverName,
             driver.driverInfo, p.properties.vendorID, p.properties.deviceID);
        if (p.properties.deviceType != VK_PHYSICAL_DEVICE_TYPE_CPU && !is_software_renderer(p.properties.deviceName)) {
            vk.physical = devices[i];
            return RESULT_PASS;
        }
        software = (int)i;
    }
    if (!allow_software || software < 0) {
        FAIL("vk_hardware", "software renderer, nothing measured");
        return RESULT_SOFTWARE;
    }
    vk.physical = devices[software];
    return RESULT_PASS;
}

static int has_extension(const char *name)
{
    static VkExtensionProperties list[MAX_EXTENSIONS];
    uint32_t count = MAX_EXTENSIONS;

    if (vkEnumerateDeviceExtensionProperties(vk.physical, NULL, &count, list) < 0)
        return 0;
    for (uint32_t i = 0; i < count; i++)
        if (!strcmp(list[i].extensionName, name))
            return 1;
    return 0;
}

static int create_device(void)
{
    static const char *const export_extensions[] = {
        VK_KHR_EXTERNAL_MEMORY_FD_EXTENSION_NAME, VK_EXT_EXTERNAL_MEMORY_DMA_BUF_EXTENSION_NAME,
    };
    VkQueueFamilyProperties families[MAX_DEVICES];
    uint32_t count = MAX_DEVICES;
    float priority = 1;

    vkGetPhysicalDeviceQueueFamilyProperties(vk.physical, &count, families);
    while (vk.family < count && !(families[vk.family].queueFlags & VK_QUEUE_GRAPHICS_BIT))
        vk.family++;
    vk.can_export = has_extension(export_extensions[0]) && has_extension(export_extensions[1]);
    VkDeviceQueueCreateInfo queue = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex = vk.family, .queueCount = 1, .pQueuePriorities = &priority };
    VkDeviceCreateInfo info = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .queueCreateInfoCount = 1,
        .pQueueCreateInfos = &queue, .enabledExtensionCount = vk.can_export ? 2 : 0,
        .ppEnabledExtensionNames = export_extensions };
    VK(vkCreateDevice(vk.physical, &info, NULL, &vk.device));
    vkGetDeviceQueue(vk.device, vk.family, 0, &vk.queue);
    return RESULT_PASS;
}

static uint32_t memory_type(uint32_t allowed)
{
    const VkMemoryPropertyFlags wanted = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    VkPhysicalDeviceMemoryProperties memory;

    vkGetPhysicalDeviceMemoryProperties(vk.physical, &memory);
    for (uint32_t i = 0; i < memory.memoryTypeCount; i++)
        if ((allowed & (1u << i)) && (memory.memoryTypes[i].propertyFlags & wanted) == wanted)
            return i;
    return UINT32_MAX;
}

static int create_target(void)
{
    VkExternalMemoryImageCreateInfo external = { .sType = VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO,
        .handleTypes = VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT };
    VkImageCreateInfo image = { .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .pNext = vk.can_export ? &external : NULL, .imageType = VK_IMAGE_TYPE_2D, .format = FORMAT,
        .extent = { SIZE, SIZE, 1 }, .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT,
        .tiling = VK_IMAGE_TILING_LINEAR, .usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT };
    VkMemoryRequirements need;

    VK(vkCreateImage(vk.device, &image, NULL, &vk.image));
    vkGetImageMemoryRequirements(vk.device, vk.image, &need);
    VkMemoryDedicatedAllocateInfo dedicated = { .sType = VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO,
        .image = vk.image };
    VkExportMemoryAllocateInfo export = { .sType = VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO,
        .pNext = &dedicated, .handleTypes = external.handleTypes };
    VkMemoryAllocateInfo allocate = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .pNext = vk.can_export ? &export : NULL, .allocationSize = need.size,
        .memoryTypeIndex = memory_type(need.memoryTypeBits) };
    VK(vkAllocateMemory(vk.device, &allocate, NULL, &vk.memory));
    VK(vkBindImageMemory(vk.device, vk.image, vk.memory, 0));
    VkImageViewCreateInfo view = { .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = vk.image,
        .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = FORMAT,
        .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 } };
    VK(vkCreateImageView(vk.device, &view, NULL, &vk.view));
    return RESULT_PASS;
}

static int create_pass(void)
{
    VkAttachmentDescription color = { .format = FORMAT, .samples = VK_SAMPLE_COUNT_1_BIT,
        .loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR, .storeOp = VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED, .finalLayout = VK_IMAGE_LAYOUT_GENERAL };
    VkAttachmentReference reference = { 0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL };
    VkSubpassDescription subpass = { .pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS,
        .colorAttachmentCount = 1, .pColorAttachments = &reference };
    VkRenderPassCreateInfo pass = { .sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO, .attachmentCount = 1,
        .pAttachments = &color, .subpassCount = 1, .pSubpasses = &subpass };
    VK(vkCreateRenderPass(vk.device, &pass, NULL, &vk.pass));
    VkFramebufferCreateInfo framebuffer = { .sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
        .renderPass = vk.pass, .attachmentCount = 1, .pAttachments = &vk.view, .width = SIZE, .height = SIZE,
        .layers = 1 };
    VK(vkCreateFramebuffer(vk.device, &framebuffer, NULL, &vk.framebuffer));
    return RESULT_PASS;
}

static int create_stages(VkPipelineShaderStageCreateInfo *stages)
{
    const uint32_t *code[2] = { tri_vert_spv, tri_frag_spv };
    const size_t size[2] = { sizeof tri_vert_spv, sizeof tri_frag_spv };
    const VkShaderStageFlagBits kind[2] = { VK_SHADER_STAGE_VERTEX_BIT, VK_SHADER_STAGE_FRAGMENT_BIT };

    for (int i = 0; i < 2; i++) {
        VkShaderModuleCreateInfo module = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
            .codeSize = size[i], .pCode = code[i] };
        stages[i] = (VkPipelineShaderStageCreateInfo){
            .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = kind[i], .pName = "main" };
        VK(vkCreateShaderModule(vk.device, &module, NULL, &stages[i].module));
    }
    return RESULT_PASS;
}

static int create_pipeline(void)
{
    VkPipelineShaderStageCreateInfo stages[2];
    VkPushConstantRange push = { VK_SHADER_STAGE_VERTEX_BIT, 0, sizeof(struct scene) };
    VkPipelineLayoutCreateInfo layout = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
        .pushConstantRangeCount = 1, .pPushConstantRanges = &push };
    VkViewport viewport = { 0, 0, SIZE, SIZE, 0, 1 };
    VkRect2D scissor = { { 0, 0 }, { SIZE, SIZE } };
    VkPipelineVertexInputStateCreateInfo input = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
    VkPipelineInputAssemblyStateCreateInfo assembly = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST };
    VkPipelineViewportStateCreateInfo view = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount = 1, .pViewports = &viewport, .scissorCount = 1, .pScissors = &scissor };
    VkPipelineRasterizationStateCreateInfo raster = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .lineWidth = 1 };
    VkPipelineMultisampleStateCreateInfo samples = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT };
    VkPipelineColorBlendAttachmentState blend = { .colorWriteMask = 0xF };
    VkPipelineColorBlendStateCreateInfo blending = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = 1,
        .pAttachments = &blend };

    VK(vkCreatePipelineLayout(vk.device, &layout, NULL, &vk.layout));
    if (create_stages(stages) != RESULT_PASS)
        return RESULT_FAIL;
    VkGraphicsPipelineCreateInfo info = { .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2, .pStages = stages, .pVertexInputState = &input, .pInputAssemblyState = &assembly,
        .pViewportState = &view, .pRasterizationState = &raster, .pMultisampleState = &samples,
        .pColorBlendState = &blending, .layout = vk.layout, .renderPass = vk.pass };
    VK(vkCreateGraphicsPipelines(vk.device, VK_NULL_HANDLE, 1, &info, NULL, &vk.pipeline));
    return RESULT_PASS;
}

static int record(const struct options *options)
{
    VkCommandPoolCreateInfo pool = { .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
        .queueFamilyIndex = vk.family };
    VkCommandBufferBeginInfo begin = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
    VkClearValue clear;
    struct scene scene;

    memcpy(clear.color.float32, clear_color, sizeof clear.color.float32);
    scene_fill(&scene, options->inject_fault);
    VK(vkCreateCommandPool(vk.device, &pool, NULL, &vk.pool));
    VkCommandBufferAllocateInfo allocate = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .commandPool = vk.pool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1 };
    VK(vkAllocateCommandBuffers(vk.device, &allocate, &vk.commands));
    VkRenderPassBeginInfo pass = { .sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO, .renderPass = vk.pass,
        .framebuffer = vk.framebuffer, .renderArea = { { 0, 0 }, { SIZE, SIZE } }, .clearValueCount = 1,
        .pClearValues = &clear };
    VkMemoryBarrier to_host = { .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER,
        .srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, .dstAccessMask = VK_ACCESS_HOST_READ_BIT };
    VK(vkBeginCommandBuffer(vk.commands, &begin));
    vkCmdBeginRenderPass(vk.commands, &pass, VK_SUBPASS_CONTENTS_INLINE);
    vkCmdBindPipeline(vk.commands, VK_PIPELINE_BIND_POINT_GRAPHICS, vk.pipeline);
    vkCmdPushConstants(vk.commands, vk.layout, VK_SHADER_STAGE_VERTEX_BIT, 0, sizeof scene, &scene);
    vkCmdDraw(vk.commands, 3, 1, 0, 0);
    vkCmdEndRenderPass(vk.commands);
    vkCmdPipelineBarrier(vk.commands, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0,
                         1, &to_host, 0, NULL, 0, NULL);
    VK(vkEndCommandBuffer(vk.commands));
    return RESULT_PASS;
}

static int submit(void)
{
    VkFenceCreateInfo info = { .sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
    VkSubmitInfo work = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1,
        .pCommandBuffers = &vk.commands };
    VkFence fence;

    VK(vkCreateFence(vk.device, &info, NULL, &fence));
    VK(vkQueueSubmit(vk.queue, 1, &work, fence));
    VK(vkWaitForFences(vk.device, 1, &fence, VK_TRUE, FENCE_TIMEOUT_NS));
    vkDestroyFence(vk.device, fence, NULL);
    return RESULT_PASS;
}

static int check_dmabuf(const VkSubresourceLayout *layout)
{
    PFN_vkGetMemoryFdKHR get_fd = (PFN_vkGetMemoryFdKHR)vkGetDeviceProcAddr(vk.device, "vkGetMemoryFdKHR");
    VkMemoryGetFdInfoKHR info = { .sType = VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR, .memory = vk.memory,
        .handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT };
    int fd = -1, result;

    if (!get_fd || get_fd(vk.device, &info, &fd) != VK_SUCCESS) {
        FAIL("vk_dmabuf", "vkGetMemoryFdKHR failed");
        return RESULT_FAIL;
    }
    result = dmabuf_check("vk_dmabuf_mmap", fd, (size_t)(layout->offset + layout->size), (uint32_t)layout->offset,
                          (uint32_t)layout->rowPitch);
    close(fd);
    return result;
}

static int read_back(int allow_software)
{
    VkImageSubresource color = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0 };
    VkSubresourceLayout layout;
    void *pixels;
    int result;

    vkGetImageSubresourceLayout(vk.device, vk.image, &color, &layout);
    VK(vkMapMemory(vk.device, vk.memory, 0, VK_WHOLE_SIZE, 0, &pixels));
    result = scene_check("vk_samples", (const uint8_t *)pixels + layout.offset, (uint32_t)layout.rowPitch);
    vkUnmapMemory(vk.device, vk.memory);
    if (vk.can_export) {
        int mapped = check_dmabuf(&layout);
        return mapped > result ? mapped : result;
    }
    if (!allow_software) {
        FAIL("vk_dmabuf", "the device cannot export a dma-buf");
        return RESULT_FAIL;
    }
    GAP("vk_dmabuf", "software device without dma-buf export");
    return result;
}

static int measure(const struct options *options)
{
    int result = pick_device(options->allow_software);

    if (result == RESULT_PASS)
        result = create_device();
    if (result == RESULT_PASS)
        result = create_target();
    if (result == RESULT_PASS)
        result = create_pass();
    if (result == RESULT_PASS)
        result = create_pipeline();
    if (result == RESULT_PASS)
        result = record(options);
    if (result == RESULT_PASS)
        result = submit();
    return result == RESULT_PASS ? read_back(options->allow_software) : result;
}

/* The process ends right after the measurement, so the objects are left to it. */
int vk_run(const struct options *options)
{
    if (create_instance() != 0) {
        FAIL("vk_instance", "no Vulkan instance (loader or ICD missing)");
        return RESULT_NO_DEVICE;
    }
    return measure(options);
}
