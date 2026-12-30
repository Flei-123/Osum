// tools/vulkan/samples.h -- four samples per pixel: triangles whose edges cut pixels, with depth, a sample mask and coverage from alpha;
//   mixed into one sample at the end of the pass and by a command, and read one by one in a shader. Included by draw.c.

enum { SAMPLES = 4 };

static int has_samples(void)
{
    VkPhysicalDeviceProperties p;
    ((PFN_vkGetPhysicalDeviceProperties)g_gipa(g_inst, "vkGetPhysicalDeviceProperties"))(g_pd, &p);
    return (p.limits.framebufferColorSampleCounts & p.limits.framebufferDepthSampleCounts & SAMPLES) != 0;
}

// three triangles that cut through each other, one for the mask and one whose alpha covers two samples
static Buf samples_scene(void)
{
    static const float v[5][3][7] = {
        { { -0.9f, -0.8f, 0.2f, 1, 0, 0, 1 }, { 0.8f, -0.63f, 0.9f, 1, 1, 0, 1 }, { -0.2f, 0.87f, 0.4f, 1, 0, 1, 1 } },
        { { 0.93f, -0.9f, 0.3f, 0, 1, 0, 1 }, { 0.71f, 0.74f, 0.35f, 0, 1, 1, 1 }, { -0.85f, 0.11f, 0.8f, 0, 0, 1, 1 } },
        { { -0.97f, 0.9f, 0.5f, 1, 1, 1, 1 }, { -0.93f, -0.95f, 0.5f, 1, 1, 1, 1 }, { 0.97f, 0.83f, 0.5f, 1, 1, 1, 1 } },
        { { 0.1f, 0.2f, 0.05f, 1, 0.5f, 0, 1 }, { 0.95f, 0.23f, 0.05f, 1, 0.5f, 0, 1 }, { 0.4f, 0.93f, 0.05f, 1, 0.5f, 0, 1 } },
        { { -0.8f, -0.1f, 0.02f, 0, 0.5f, 1, 0.4f }, { 0.35f, -0.17f, 0.02f, 0, 0.5f, 1, 0.4f }, { -0.3f, 0.6f, 0.02f, 0, 0.5f, 1, 0.4f } },
    };
    return mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
}

typedef struct { Target many, one; Img copy; } SampleTargets;

static SampleTargets samples_targets(void)
{
    SampleTargets s = { .one = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0) };
    g_samples = SAMPLES;
    s.many.fmt = s.one.fmt;
    s.many.color = mkimg(s.one.fmt, W, H, VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_SAMPLED_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
    s.many.depth = mkimg(VK_FORMAT_D32_SFLOAT, W, H, VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | VK_IMAGE_USAGE_SAMPLED_BIT, VK_IMAGE_ASPECT_DEPTH_BIT);
    g_samples = 1;
    s.copy = mkimg(s.one.fmt, W, H, VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
    return s;
}

static void samples_draw(void)
{
    static const VkSampleMask half = 0x6;
    VkDescriptorSetLayout none;
    PipeDesc d = { "depth.vert", "tri.frag", VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_D32_SFLOAT, 0, 1, 2, 28, { F3[0], F3[1] }, { 0, 12 }, mklayout(0, 0, &none) };
    d.samples = SAMPLES;
    const VkPipeline plain = mkpipe(&d);
    d.mask = &half;
    const VkPipeline masked = mkpipe(&d);
    d.mask = 0;
    d.alpha_covers = 1;
    const VkPipeline alpha = mkpipe(&d);
    VkDescriptorSetLayout nothing;
    PipeDesc own = full_desc("some_samples.frag", d.color, mklayout(0, 0, &nothing));
    own.depth = d.depth;
    own.samples = SAMPLES;
    const VkPipeline chosen = mkpipe(&own);
    d.alpha_covers = 0;
    d.nowrite = 1;
    d.dopx = VK_COMPARE_OP_EQUAL + 1;
    d.fs = "sample_bit.frag";
    const VkPipeline again = mkpipe(&d);
    check("pipelines with samples", plain && masked && alpha && chosen && again);
    const Buf vertices = samples_scene();
    const VkDeviceSize off = 0;
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindVertexBuffers(cb, 0, 1, &vertices.b, &off);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, plain);
    vkCmdDraw(cb, 9, 1, 0, 0);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, masked);
    vkCmdDraw(cb, 3, 1, 9, 0);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, alpha);
    vkCmdDraw(cb, 3, 1, 12, 0);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, again);
    vkCmdDraw(cb, 9, 1, 0, 0);
    set_vp(3, 2, 17, 13, 0, 0, W, H);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, chosen);
    vkCmdDraw(cb, 3, 1, 0, 0);
}

static VkDescriptorSet samples_set(const SampleTargets *s, VkPipelineLayout *lay)
{
    const VkDescriptorSetLayoutBinding b = { 0, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 2, VK_SHADER_STAGE_FRAGMENT_BIT, 0 };
    const VkSampler near = mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_REPEAT, 0.0f, 0);
    const VkDescriptorImageInfo ii[2] = { { near, s->many.color.v, VK_IMAGE_LAYOUT_GENERAL }, { near, s->many.depth.v, VK_IMAGE_LAYOUT_GENERAL } };
    VkDescriptorSetLayout dsl;
    const VkDescriptorSet set = set_of(&b, &dsl, lay);
    const VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = set, .descriptorCount = 2, .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = ii };
    vkUpdateDescriptorSets(dev, 1, &w, 0, 0);
    return set;
}

static void samples_read(const SampleTargets *s)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkPipelineLayout lay;
    const VkDescriptorSet set = samples_set(s, &lay);
    PipeDesc d = full_desc("samples.frag", t.fmt, lay);
    const VkPipeline p = mkpipe(&d);
    full_draws("samples_read", &t, &p, 1, lay, set);
}

static void case_samples(void)
{
    if (!has_samples()) {
        printf("VK skip samples\nVK skip samples_command\nVK skip samples_read\n");
        return;
    }
    SampleTargets s = samples_targets();
    Buf mixed = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT), copied = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    transition(s.one.color.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    g_mixed = s.one.color.v;
    begin_pass(&s.many, 0.1f, 0.2f, 0.3f, 1.0f);
    g_mixed = 0;
    samples_draw();
    vkCmdEndRendering(cb);
    transition(s.many.color.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_GENERAL);
    transition(s.many.depth.i, VK_IMAGE_ASPECT_DEPTH_BIT, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_GENERAL);
    transition(s.copy.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL);
    const VkClearColorValue grey = { { 0.5f, 0.5f, 0.5f, 1.0f } };
    const VkImageSubresourceRange all = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
    vkCmdClearColorImage(cb, s.copy.i, VK_IMAGE_LAYOUT_GENERAL, &grey, 1, &all);
    const VkImageSubresourceLayers layer = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 };
    const VkImageResolve part = { layer, { 5, 3, 0 }, layer, { 9, 8, 0 }, { W - 12, H - 11, 1 } };
    vkCmdResolveImage(cb, s.many.color.i, VK_IMAGE_LAYOUT_GENERAL, s.copy.i, VK_IMAGE_LAYOUT_GENERAL, 1, &part);
    const VkBufferImageCopy c = { .imageSubresource = layer, .imageExtent = { W, H, 1 } };
    transition(s.copy.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_GENERAL, VK_IMAGE_LAYOUT_GENERAL);
    vkCmdCopyImageToBuffer(cb, s.copy.i, VK_IMAGE_LAYOUT_GENERAL, copied.b, 1, &c);
    readback(&s.one, "samples", &mixed, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    write_picture("samples_command", copied.p, 0);
    samples_read(&s);
}
