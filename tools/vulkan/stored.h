// tools/vulkan/stored.h -- images and buffers that compute shaders write: every kind of storage image, atomics, shared memory and barriers.
//   Included by draw.c.

enum { STORED = 6 }; // layers, counts, volume, rows, totals, picture

typedef struct { VkImageView view[3]; VkBufferView rows; VkDescriptorBufferInfo totals, picture; } Stored;

static const VkDescriptorType g_stored_kinds[STORED] = { VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
    VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER };

// an image of zeros in the layout for shaders that write; records into cb
static VkImageView stored_image(VkImageViewType kind, VkFormat format, VkExtent3D size, uint32_t layers)
{
    VkImageCreateInfo ii = { .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = size.depth > 1 ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D, .format = format, .extent = size, .mipLevels = 1,
        .arrayLayers = layers, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL, .usage = VK_IMAGE_USAGE_STORAGE_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT };
    VkImage i;
    check("an image that shaders write", vkCreateImage(dev, &ii, 0, &i) == VK_SUCCESS);
    bind_new_memory(i);
    VkImageSubresourceRange all = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, layers };
    VkImageMemoryBarrier b = { .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, .dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED,
        .newLayout = VK_IMAGE_LAYOUT_GENERAL, .image = i, .subresourceRange = all };
    vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, 0, 0, 0, 1, &b);
    VkClearColorValue zero = { { 0 } };
    vkCmdClearColorImage(cb, i, VK_IMAGE_LAYOUT_GENERAL, &zero, 1, &all);
    VkImageViewCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = i, .viewType = kind, .format = format, .subresourceRange = all };
    VkImageView v;
    vkCreateImageView(dev, &vi, 0, &v);
    return v;
}

static Kernel stored_kernel(const char *name, const Stored *s)
{
    VkDescriptorSetLayoutBinding b[STORED];
    VkDescriptorPoolSize ps[STORED];
    for (uint32_t i = 0; i < STORED; i++) {
        b[i] = (VkDescriptorSetLayoutBinding){ i, g_stored_kinds[i], 1, VK_SHADER_STAGE_COMPUTE_BIT, 0 };
        ps[i] = (VkDescriptorPoolSize){ g_stored_kinds[i], 1 };
    }
    Kernel k = build_kernel(name, 0, b, STORED);
    VkDescriptorPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = STORED, .pPoolSizes = ps };
    VkDescriptorPool pool;
    vkCreateDescriptorPool(dev, &pi, 0, &pool);
    VkDescriptorSetAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = &k.sets };
    vkAllocateDescriptorSets(dev, &ai, &k.set);
    for (uint32_t i = 0; i < STORED; i++) {
        VkDescriptorImageInfo ii = { .imageView = i < 3 ? s->view[i] : 0, .imageLayout = VK_IMAGE_LAYOUT_GENERAL };
        VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = k.set, .dstBinding = i, .descriptorCount = 1, .descriptorType = g_stored_kinds[i],
            .pImageInfo = &ii, .pTexelBufferView = &s->rows, .pBufferInfo = i == 4 ? &s->totals : &s->picture };
        vkUpdateDescriptorSets(dev, 1, &w, 0, 0);
    }
    return k;
}

static void case_stored(void)
{
    static const uint32_t start[8] = { 0, 1000, 0, 0, 0, 5, 0, (uint32_t)-1000 };
    uint32_t none[H] = { 0 };
    Buf totals = mkvec(start, sizeof start, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT), rows = mkvec(none, sizeof none, VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT);
    Buf picture = mkbuf(W * H * 4, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT);
    begin();
    Stored s = { { stored_image(VK_IMAGE_VIEW_TYPE_2D_ARRAY, VK_FORMAT_R8G8B8A8_UNORM, (VkExtent3D){ W, H, 1 }, 2), stored_image(VK_IMAGE_VIEW_TYPE_2D, VK_FORMAT_R32_UINT, (VkExtent3D){ W, H, 1 }, 1),
        stored_image(VK_IMAGE_VIEW_TYPE_3D, VK_FORMAT_R16G16B16A16_SFLOAT, (VkExtent3D){ W / 4, H / 4, 3 }, 1) }, view_of(&rows, VK_FORMAT_R32_UINT, 0, VK_WHOLE_SIZE),
        { totals.b, 0, VK_WHOLE_SIZE }, { picture.b, 0, VK_WHOLE_SIZE } };
    Kernel first = stored_kernel("scatter.comp", &s), second = stored_kernel("collect.comp", &s);
    use_kernel(&first, W, H);
    vkCmdDispatch(cb, W / 8 + 1, H / 5 + 1, 1); // one more than fits
    after_writes();
    use_kernel(&second, W, H);
    vkCmdDispatch(cb, W / 8, H / 4, 1);
    submit_kernels("stored");
    write_picture("stored", picture.p, 0);
}
