// tools/vulkan/images.h -- pictures of textures with levels, layers, faces and depth, of targets inside of them, of several targets at once and
//   of passes that read what the pass before drew. Included by draw.c.

typedef struct { VkFormat format; uint32_t w, h, d, levels, layers; VkImageViewType view; } Shape;

static VkImageAspectFlags aspect_of(VkFormat f) { return f == VK_FORMAT_D16_UNORM || f == VK_FORMAT_D32_SFLOAT ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT; }

static VkImageView mkview(VkImage i, VkFormat f, VkImageViewType type, uint32_t level, uint32_t levels, uint32_t layer, uint32_t layers)
{
    VkImageViewCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = i, .viewType = type, .format = f, .subresourceRange = { aspect_of(f), level, levels, layer, layers } };
    VkImageView v = 0;
    vkCreateImageView(dev, &vi, 0, &v);
    return v;
}

static Img mkshape(const Shape *s, VkImageUsageFlags usage)
{
    Img r = {0};
    VkImageCreateInfo ii = { .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .flags = s->view == VK_IMAGE_VIEW_TYPE_CUBE ? VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT : 0,
        .imageType = s->view == VK_IMAGE_VIEW_TYPE_3D ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D, .format = s->format, .extent = { s->w, s->h, s->d }, .mipLevels = s->levels, .arrayLayers = s->layers,
        .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL, .usage = usage };
    check("an image with levels and layers", vkCreateImage(dev, &ii, 0, &r.i) == VK_SUCCESS);
    bind_new_memory(r.i);
    r.v = mkview(r.i, s->format, s->view, 0, s->levels, 0, s->layers);
    return r;
}

static VkSampler mksampler(VkFilter filter, VkSamplerAddressMode wrap, float highest, int compare)
{
    VkSamplerCreateInfo si = { .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = filter, .minFilter = filter, .mipmapMode = highest > 0 ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST,
        .addressModeU = wrap, .addressModeV = wrap, .addressModeW = wrap, .maxLod = highest, .compareEnable = compare, .compareOp = VK_COMPARE_OP_LESS, .borderColor = VK_BORDER_COLOR_FLOAT_OPAQUE_WHITE };
    VkSampler s = 0;
    vkCreateSampler(dev, &si, 0, &s);
    return s;
}

static void whole_transition(VkImage i, VkFormat f, VkImageLayout from, VkImageLayout to)
{
    VkImageMemoryBarrier b = { .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, .srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT, .dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, .oldLayout = from,
        .newLayout = to, .image = i, .subresourceRange = { aspect_of(f), 0, VK_REMAINING_MIP_LEVELS, 0, VK_REMAINING_ARRAY_LAYERS } };
    vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, 0, 0, 0, 1, &b);
}

// something different in every texel, slice and level
static void paint(uint8_t *p, uint32_t x, uint32_t y, uint32_t slice, uint32_t level)
{
    p[0] = (uint8_t)(x * 29 + slice * 60);
    p[1] = (uint8_t)(y * 37 + level * 90);
    p[2] = ((x ^ y ^ slice) & 1) ? 220 : 40;
    p[3] = (uint8_t)(255 - x * 3);
}

// all levels of all slices from one buffer
static void upload(const Shape *s, VkImage image)
{
    Buf b = mkbuf(1 << 20, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    size_t at = 0;
    for (uint32_t level = 0; level < s->levels; level++) {
        uint32_t w = s->w >> level ? s->w >> level : 1, h = s->h >> level ? s->h >> level : 1, d = s->d >> level ? s->d >> level : 1;
        VkBufferImageCopy c = { .bufferOffset = at, .imageSubresource = { aspect_of(s->format), level, 0, s->layers }, .imageExtent = { w, h, d } };
        for (uint32_t slice = 0; slice < d * s->layers; slice++)
            for (uint32_t y = 0; y < h; y++)
                for (uint32_t x = 0; x < w; x++, at += 4) paint(b.p + at, x, y, slice, level);
        vkCmdCopyBufferToImage(cb, b.b, image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
    }
}

static PipeDesc full_desc(const char *fs, VkFormat format, VkPipelineLayout lay)
{
    static const VkPipelineVertexInputStateCreateInfo no_input = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
    return (PipeDesc){ .vs = "full.vert", .fs = fs, .color = format, .layout = lay, .input = &no_input };
}

// the whole picture through one shader that reads one texture; the commands so far filled the texture
static void show(const char *name, const char *fs, const Img *image, VkSampler sampler)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout dsl;
    VkPipelineLayout lay = mklayout(1, 0, &dsl);
    VkDescriptorSet set = mkset(dsl, 1, image->v, sampler, 0, 0, 0);
    PipeDesc d = full_desc(fs, t.fmt, lay);
    VkPipeline p = mkpipe(&d);
    check("pipeline of a texture", p != 0);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p);
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, lay, 0, 1, &set, 0, 0);
    vkCmdDraw(cb, 3, 1, 0, 0);
    finish(&t, name, &rb);
}

enum { READ_AND_FILL = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT };

static void show_shape(const char *name, const char *fs, Shape s, VkSampler sampler)
{
    Img i = mkshape(&s, READ_AND_FILL);
    begin();
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL);
    upload(&s, i.i);
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    show(name, fs, &i, sampler);
}

// every level is half of the one above, made by blits
static void case_smaller(void)
{
    const Shape s = { VK_FORMAT_R8G8B8A8_UNORM, 32, 32, 1, 5, 1, VK_IMAGE_VIEW_TYPE_2D };
    Shape top = s;
    top.levels = 1;
    Img i = mkshape(&s, READ_AND_FILL | VK_IMAGE_USAGE_TRANSFER_SRC_BIT);
    begin();
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL);
    upload(&top, i.i);
    for (uint32_t level = 1; level < s.levels; level++) {
        whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_GENERAL);
        VkImageBlit b = { .srcSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, level - 1, 0, 1 }, .srcOffsets = { { 0, 0, 0 }, { 64 >> level, 64 >> level, 1 } },
            .dstSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, level, 0, 1 }, .dstOffsets = { { 0, 0, 0 }, { 32 >> level, 32 >> level, 1 } } };
        vkCmdBlitImage(cb, i.i, VK_IMAGE_LAYOUT_GENERAL, i.i, VK_IMAGE_LAYOUT_GENERAL, 1, &b, VK_FILTER_LINEAR);
    }
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    show("smaller", "implicit.frag", &i, mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT, 4.0f, 0));
}

// a triangle into one level of one layer, the other ones must stay
static void case_inside(void)
{
    const Shape s = { VK_FORMAT_R8G8B8A8_UNORM, 32, 32, 1, 2, 4, VK_IMAGE_VIEW_TYPE_2D_ARRAY };
    Img i = mkshape(&s, READ_AND_FILL | VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT);
    VkDescriptorSetLayout dsl;
    PipeDesc d = { "tri.vert", "tri.frag", s.format, VK_FORMAT_UNDEFINED, 0, 0, 2, 24, { VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT }, { 0, 8 }, mklayout(0, 0, &dsl) };
    VkPipeline p = mkpipe(&d);
    Buf vb = mkvec(tri_data, sizeof tri_data, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    begin();
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL);
    upload(&s, i.i);
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_GENERAL);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p);
    VkDeviceSize off = 0;
    vkCmdBindVertexBuffers(cb, 0, 1, &vb.b, &off);
    for (uint32_t k = 0; k < 3; k++) {
        const uint32_t level = k % 2, size = s.w >> level;
        VkRenderingAttachmentInfo ca = { .sType = VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO, .imageView = mkview(i.i, s.format, VK_IMAGE_VIEW_TYPE_2D, level, 1, k + 1, 1), .imageLayout = VK_IMAGE_LAYOUT_GENERAL,
            .loadOp = k == 1 ? VK_ATTACHMENT_LOAD_OP_CLEAR : VK_ATTACHMENT_LOAD_OP_LOAD, .storeOp = VK_ATTACHMENT_STORE_OP_STORE, .clearValue = { .color = { .float32 = { 0.2f, 0.7f, 0.9f, 1.0f } } } };
        VkRenderingInfo ri = { .sType = VK_STRUCTURE_TYPE_RENDERING_INFO, .renderArea = { { 0, 0 }, { size, size } }, .layerCount = 1, .colorAttachmentCount = 1, .pColorAttachments = &ca };
        vkCmdBeginRendering(cb, &ri);
        set_vp(0, 0, (int)size, (int)size, 0, 0, (int)size, (int)size);
        vkCmdDraw(cb, 3, 1, 0, 0);
        vkCmdEndRendering(cb);
    }
    whole_transition(i.i, s.format, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    show("inside", "layers.frag", &i, mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER, 1.0f, 0));
}

static void case_shadow(const char *name, VkFormat format)
{
    enum { N = 16 };
    const Shape s = { format, N, N, 1, 1, 1, VK_IMAGE_VIEW_TYPE_2D };
    Img i = mkshape(&s, READ_AND_FILL);
    Buf b = mkbuf(N * N * 4, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    for (int k = 0; k < N * N; k++) {
        const float depth = (float)(k * 7 % 16) / 15.0f;
        if (format == VK_FORMAT_D16_UNORM) ((uint16_t *)b.p)[k] = (uint16_t)(depth * 65535.0f); else ((float *)b.p)[k] = depth;
    }
    VkBufferImageCopy c = { .imageSubresource = { VK_IMAGE_ASPECT_DEPTH_BIT, 0, 0, 1 }, .imageExtent = { N, N, 1 } };
    begin();
    whole_transition(i.i, format, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL);
    vkCmdCopyBufferToImage(cb, b.b, i.i, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
    whole_transition(i.i, format, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    show(name, "shadow.frag", &i, mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, 0.0f, 1));
}

// ---- several targets: the first subpass draws two pictures, the second one reads both

static VkRenderPass merging_pass(const VkFormat *formats)
{
    VkAttachmentDescription ad[3];
    for (int k = 0; k < 3; k++) ad[k] = (VkAttachmentDescription){ .format = formats[k], .samples = VK_SAMPLE_COUNT_1_BIT, .loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR, .storeOp = VK_ATTACHMENT_STORE_OP_STORE,
        .finalLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL };
    const VkAttachmentReference drawn[2] = { { 0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL }, { 1, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL } };
    const VkAttachmentReference read[2] = { { 0, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL }, { 1, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL } }, last = { 2, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL };
    const VkSubpassDescription sp[2] = { { .colorAttachmentCount = 2, .pColorAttachments = drawn }, { .inputAttachmentCount = 2, .pInputAttachments = read, .colorAttachmentCount = 1, .pColorAttachments = &last } };
    const VkSubpassDependency dep = { 0, 1, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, VK_ACCESS_INPUT_ATTACHMENT_READ_BIT, VK_DEPENDENCY_BY_REGION_BIT };
    VkRenderPassCreateInfo ri = { .sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO, .attachmentCount = 3, .pAttachments = ad, .subpassCount = 2, .pSubpasses = sp, .dependencyCount = 1, .pDependencies = &dep };
    VkRenderPass rp = 0;
    check("render pass with two subpasses", vkCreateRenderPass(dev, &ri, 0, &rp) == VK_SUCCESS);
    return rp;
}

static VkDescriptorSet input_set(VkDescriptorSetLayout *dsl, const VkImageView *views)
{
    const VkDescriptorSetLayoutBinding b[2] = { { 0, VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT, 1, VK_SHADER_STAGE_FRAGMENT_BIT, 0 }, { 1, VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT, 1, VK_SHADER_STAGE_FRAGMENT_BIT, 0 } };
    VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = 2, .pBindings = b };
    vkCreateDescriptorSetLayout(dev, &li, 0, dsl);
    const VkDescriptorPoolSize ps = { VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT, 2 };
    VkDescriptorPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &ps };
    VkDescriptorPool pool = 0;
    vkCreateDescriptorPool(dev, &pi, 0, &pool);
    VkDescriptorSetAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = dsl };
    VkDescriptorSet set = 0;
    vkAllocateDescriptorSets(dev, &ai, &set);
    for (uint32_t k = 0; k < 2; k++) {
        VkDescriptorImageInfo ii = { 0, views[k], VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL };
        VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = set, .dstBinding = k, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT, .pImageInfo = &ii };
        vkUpdateDescriptorSets(dev, 1, &w, 0, 0);
    }
    return set;
}

static void case_subpasses(void)
{
    const VkFormat formats[3] = { VK_FORMAT_B8G8R8A8_UNORM, VK_FORMAT_R16G16B16A16_SFLOAT, VK_FORMAT_R8G8B8A8_UNORM };
    const VkPipelineColorBlendAttachmentState mix[2] = { { .colorWriteMask = 7 },
        { .blendEnable = 1, .srcColorBlendFactor = VK_BLEND_FACTOR_ONE, .dstColorBlendFactor = VK_BLEND_FACTOR_ONE, .srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE, .colorWriteMask = 15 } };
    Img im[3];
    for (int k = 0; k < 3; k++) im[k] = mkimg(formats[k], W, H, VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | (k < 2 ? VK_IMAGE_USAGE_INPUT_ATTACHMENT_BIT : VK_IMAGE_USAGE_TRANSFER_SRC_BIT), VK_IMAGE_ASPECT_COLOR_BIT);
    const VkImageView views[3] = { im[0].v, im[1].v, im[2].v };
    VkRenderPass rp = merging_pass(formats);
    VkFramebufferCreateInfo fi = { .sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO, .renderPass = rp, .attachmentCount = 3, .pAttachments = views, .width = W, .height = H, .layers = 1 };
    VkFramebuffer fb = 0;
    vkCreateFramebuffer(dev, &fi, 0, &fb);
    VkDescriptorSetLayout none, dsl = 0;
    VkDescriptorSet set = input_set(&dsl, views);
    VkPipelineLayoutCreateInfo pl = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &dsl };
    VkPipelineLayout lay = 0;
    vkCreatePipelineLayout(dev, &pl, 0, &lay);
    PipeDesc two = full_desc("two.frag", formats[0], mklayout(0, 0, &none)), merge = full_desc("merge.frag", formats[2], lay);
    two.targets = 2;
    two.mix = mix;
    merge.subpass = 1;
    g_rp = rp;
    VkPipeline p2 = mkpipe(&two), pm = mkpipe(&merge);
    g_rp = 0;
    check("pipelines of two subpasses", p2 && pm);
    begin();
    const VkClearValue cv[3] = { { .color = { .float32 = { 0.2f, 0.4f, 0.6f, 0.7f } } }, { .color = { .float32 = { 0.5f, -0.5f, 0.0f, 1.0f } } }, { .color = { .float32 = { 1, 1, 1, 1 } } } };
    VkRenderPassBeginInfo bi = { .sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO, .renderPass = rp, .framebuffer = fb, .renderArea = { { 0, 0 }, { W, H } }, .clearValueCount = 3, .pClearValues = cv };
    vkCmdBeginRenderPass(cb, &bi, VK_SUBPASS_CONTENTS_INLINE);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p2);
    set_vp(0, 0, W, H, 0, 0, W, H - 8);
    vkCmdDraw(cb, 3, 1, 0, 0);
    vkCmdNextSubpass(cb, VK_SUBPASS_CONTENTS_INLINE);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, pm);
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, lay, 0, 1, &set, 0, 0);
    vkCmdDraw(cb, 3, 1, 0, 0);
    vkCmdEndRenderPass(cb);
    Target t = { .color = im[2], .fmt = formats[2] };
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    readback(&t, "subpasses", &rb, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
}

static void case_images(void)
{
    const VkFormat rgba = VK_FORMAT_R8G8B8A8_UNORM, srgb = VK_FORMAT_R8G8B8A8_SRGB;
    show_shape("mips", "mips.frag", (Shape){ rgba, 32, 32, 1, 6, 1, VK_IMAGE_VIEW_TYPE_2D }, mksampler(VK_FILTER_LINEAR, VK_SAMPLER_ADDRESS_MODE_REPEAT, 5.0f, 0));
    show_shape("mips_srgb", "mips.frag", (Shape){ srgb, 30, 17, 1, 5, 1, VK_IMAGE_VIEW_TYPE_2D }, mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT, 4.0f, 0));
    show_shape("layers", "layers.frag", (Shape){ rgba, 9, 7, 1, 2, 4, VK_IMAGE_VIEW_TYPE_2D_ARRAY }, mksampler(VK_FILTER_LINEAR, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER, 1.0f, 0));
    show_shape("cube", "cube.frag", (Shape){ rgba, 8, 8, 1, 2, 6, VK_IMAGE_VIEW_TYPE_CUBE }, mksampler(VK_FILTER_LINEAR, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, 1.0f, 0));
    show_shape("volume", "volume.frag", (Shape){ rgba, 8, 6, 5, 2, 1, VK_IMAGE_VIEW_TYPE_3D }, mksampler(VK_FILTER_LINEAR, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, 1.0f, 0));
    case_smaller();
    case_inside();
    case_shadow("shadow", VK_FORMAT_D32_SFLOAT);
    case_shadow("shadow16", VK_FORMAT_D16_UNORM);
    case_subpasses();
}
