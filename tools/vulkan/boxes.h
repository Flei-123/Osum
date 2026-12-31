// SPDX-License-Identifier: GPL-2.0-only
// tools/vulkan/boxes.h -- a grid of boxes whose place and color are uniforms pushed into the command buffer, as Zink does it for OpenGL.
//   Included by draw.c for repeats.h and bench_pushes.h.

enum { BOX_STRIDE = 64 };

typedef struct { VkDescriptorBufferInfo box, tint; } BoxData;
typedef struct { VkPipelineLayout lay; VkPipeline pipe; VkDescriptorUpdateTemplate how; Buf uniforms; } Boxes;

// for every box its place and its color, one after the other. w, h: size of a box, the whole picture is 2
static Buf boxes_uniforms(int columns, int rows, float w, float h)
{
    Buf b = mkbuf((size_t)(columns * rows) * 2 * BOX_STRIDE, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT);
    for (int i = 0; i < columns * rows; i++) {
        const float box[4] = { -1 + (float)(i % columns) * 2 / (float)columns, -1 + (float)(i / columns) * 2 / (float)rows, w, h };
        const float tint[4] = { (float)(i % 7) / 7, (float)(i % 11) / 11, (float)(i % 13) / 13, 1 };
        memcpy(b.p + i * 2 * BOX_STRIDE, box, sizeof box);
        memcpy(b.p + (i * 2 + 1) * BOX_STRIDE, tint, sizeof tint);
    }
    return b;
}

static Boxes boxes_new(VkFormat format, int columns, int rows, float w, float h)
{
    Boxes s = { .uniforms = boxes_uniforms(columns, rows, w, h) };
    const VkDescriptorSetLayoutBinding b[2] = { { 0, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1, VK_SHADER_STAGE_VERTEX_BIT, 0 }, { 1, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1, VK_SHADER_STAGE_FRAGMENT_BIT, 0 } };
    const VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_PUSH_DESCRIPTOR_BIT_KHR, .bindingCount = 2, .pBindings = b };
    VkDescriptorSetLayout set = 0;
    vkCreateDescriptorSetLayout(dev, &li, 0, &set);
    const VkPipelineLayoutCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &set };
    vkCreatePipelineLayout(dev, &pi, 0, &s.lay);
    const VkDescriptorUpdateTemplateEntry e[2] = { { 0, 0, 1, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, offsetof(BoxData, box), 0 }, { 1, 0, 1, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, offsetof(BoxData, tint), 0 } };
    const VkDescriptorUpdateTemplateCreateInfo ti = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_UPDATE_TEMPLATE_CREATE_INFO, .descriptorUpdateEntryCount = 2, .pDescriptorUpdateEntries = e,
        .templateType = VK_DESCRIPTOR_UPDATE_TEMPLATE_TYPE_PUSH_DESCRIPTORS_KHR, .pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS, .pipelineLayout = s.lay };
    vkCreateDescriptorUpdateTemplate(dev, &ti, 0, &s.how);
    const VkPipelineVertexInputStateCreateInfo none = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
    const PipeDesc d = { .vs = "box.vert", .fs = "box.frag", .color = format, .layout = s.lay, .input = &none, .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP + 1 };
    s.pipe = mkpipe(&d);
    return s;
}

static void push_box(Boxes *s, int i)
{
    const BoxData data = { { s->uniforms.b, (VkDeviceSize)i * 2 * BOX_STRIDE, 16 }, { s->uniforms.b, ((VkDeviceSize)i * 2 + 1) * BOX_STRIDE, 16 } };
    vkCmdPushDescriptorSetWithTemplateKHR(cb, s->how, s->lay, 0, &data);
}
