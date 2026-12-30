// tools/vulkan/results.h -- what a pixel shader hands on besides one color: a second color for the blend factors, a sample mask, depth
//   outside of the view; and textures whose number the shader computes. Included by draw.c.

// one binding
static VkDescriptorSet set_of(const VkDescriptorSetLayoutBinding *b, VkDescriptorSetLayout *dsl, VkPipelineLayout *lay)
{
    const VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = 1, .pBindings = b };
    vkCreateDescriptorSetLayout(dev, &li, 0, dsl);
    const VkPipelineLayoutCreateInfo pl = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = dsl };
    vkCreatePipelineLayout(dev, &pl, 0, lay);
    const VkDescriptorPoolSize ps = { b->descriptorType, b->descriptorCount };
    const VkDescriptorPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &ps };
    VkDescriptorPool pool = 0;
    vkCreateDescriptorPool(dev, &pi, 0, &pool);
    const VkDescriptorSetAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = dsl };
    VkDescriptorSet set = 0;
    vkAllocateDescriptorSets(dev, &ai, &set);
    return set;
}

static void full_draws(const char *name, Target *t, const VkPipeline *pipes, int n, VkPipelineLayout lay, VkDescriptorSet set)
{
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    begin_pass(t, 0.6f, 0.3f, 0.8f, 0.5f);
    set_vp(0, 0, W, H, 0, 0, W, H);
    for (int k = 0; k < n; k++) {
        check("pipeline of a result", pipes[k] != 0);
        vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, pipes[k]);
        if (set) vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, lay, 0, 1, &set, 0, 0);
        vkCmdDraw(cb, 3, 1, 3 * k, 0);
    }
    finish(t, name, &rb);
}

static void case_second_color(void)
{
    const VkPipelineColorBlendAttachmentState mix = { .blendEnable = 1, .srcColorBlendFactor = VK_BLEND_FACTOR_SRC1_COLOR, .dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC1_COLOR,
        .srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC1_ALPHA, .dstAlphaBlendFactor = VK_BLEND_FACTOR_SRC1_ALPHA, .colorWriteMask = 15 };
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout none;
    PipeDesc d = full_desc("dual.frag", t.fmt, mklayout(0, 0, &none));
    d.mix = &mix;
    const VkPipeline p = mkpipe(&d);
    full_draws("second_color", &t, &p, 1, d.layout, 0);
}

static void case_sample_mask(void)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout none;
    PipeDesc d = full_desc("masked.frag", t.fmt, mklayout(0, 0, &none));
    const VkPipeline p = mkpipe(&d);
    full_draws("sample_mask", &t, &p, 1, d.layout, 0);
}

// the planes at both ends of the view show where the first one was moved to them
static void case_depth_clamp(void)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 1);
    VkDescriptorSetLayout none;
    PipeDesc d = full_desc("plane.frag", t.fmt, mklayout(0, 0, &none));
    d.vs = "plane.vert";
    d.depth = VK_FORMAT_D32_SFLOAT;
    d.depth_test = d.clamp = 1;
    d.dopx = 1 + VK_COMPARE_OP_ALWAYS;
    const VkPipeline first = mkpipe(&d);
    d.dopx = 1 + VK_COMPARE_OP_EQUAL;
    const VkPipeline ends = mkpipe(&d), all[3] = { first, ends, ends };
    full_draws("depth_clamp", &t, all, 3, d.layout, 0);
}

static void case_picked(void)
{
    enum { N = 4 };
    const VkDescriptorSetLayoutBinding b = { 0, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, N, VK_SHADER_STAGE_FRAGMENT_BIT, 0 };
    VkDescriptorSetLayout dsl;
    VkPipelineLayout lay;
    const VkDescriptorSet set = set_of(&b, &dsl, &lay);
    VkDescriptorImageInfo ii[N];
    for (int k = 0; k < N; k++) ii[k] = (VkDescriptorImageInfo){ mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_REPEAT, 0.0f, 0), pattern_texture(k + 20).v, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL };
    const VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = set, .descriptorCount = N, .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = ii };
    vkUpdateDescriptorSets(dev, 1, &w, 0, 0);
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    PipeDesc d = full_desc("picked.frag", t.fmt, lay);
    const VkPipeline p = mkpipe(&d);
    full_draws("picked", &t, &p, 1, lay, set);
}

static void case_results(void)
{
    case_second_color();
    case_sample_mask();
    case_depth_clamp();
    case_picked();
}
