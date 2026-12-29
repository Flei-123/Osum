// SPDX-License-Identifier: GPL-2.0-only
// tools/vulkan/shaders.h -- scenes that draw one shader each: the fragment shaders of tools/spirv/shaders and every kind of the real
//   fUi shader. Included by draw.c; the pictures are compared with lavapipe by tools/vulkan/run.sh.

enum { TEX = 32, FUI_KINDS = 18 };

// kinds: one character per binding, 's' = sampler, 'u' = uniform buffer, '.' = not used
typedef struct { VkPipelineLayout layout; VkDescriptorSet set; } Bound;

static Img pattern_texture(int salt)
{
    static uint8_t texels[TEX * TEX * 4];
    for (int i = 0; i < TEX * TEX; i++) {
        uint32_t v = (uint32_t)(i + 1) * 2654435761u ^ (uint32_t)salt * 40503u;
        for (int k = 0; k < 4; k++) texels[i * 4 + k] = (uint8_t)((v >> (8 * k)) & 255);
    }
    Img tex = mkimg(VK_FORMAT_R8G8B8A8_UNORM, TEX, TEX, VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
    Buf data = mkvec(texels, sizeof texels, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    begin();
    transition(tex.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    VkBufferImageCopy c = { .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .imageExtent = { TEX, TEX, 1 } };
    vkCmdCopyBufferToImage(cb, data.b, tex.i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &c);
    transition(tex.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    check("texture upload", submit_wait());
    return tex;
}

static VkSampler clamp_sampler(VkFilter filter)
{
    VkSamplerCreateInfo sci = { .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = filter, .minFilter = filter,
        .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE };
    VkSampler s = 0;
    vkCreateSampler(dev, &sci, 0, &s);
    return s;
}

static Bound bind_all(const char *kinds, VkFilter filter, const void *uniforms, size_t bytes)
{
    Bound r = { 0, 0 };
    uint32_t n = 0;
    VkDescriptorSetLayoutBinding b[4];
    for (uint32_t i = 0; kinds[i]; i++) {
        if (kinds[i] == '.') continue;
        VkDescriptorType type = kinds[i] == 's' ? VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER;
        b[n++] = (VkDescriptorSetLayoutBinding){ .binding = i, .descriptorType = type, .descriptorCount = 1, .stageFlags = VK_SHADER_STAGE_ALL_GRAPHICS };
    }
    VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = n, .pBindings = b };
    VkDescriptorSetLayout dsl = 0;
    vkCreateDescriptorSetLayout(dev, &li, 0, &dsl);
    VkPipelineLayoutCreateInfo pl = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &dsl };
    vkCreatePipelineLayout(dev, &pl, 0, &r.layout);
    VkDescriptorPoolSize ps[2] = { { VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 4 }, { VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 4 } };
    VkDescriptorPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 2, .pPoolSizes = ps };
    VkDescriptorPool pool = 0;
    vkCreateDescriptorPool(dev, &pi, 0, &pool);
    VkDescriptorSetAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = &dsl };
    vkAllocateDescriptorSets(dev, &ai, &r.set);
    VkSampler smp = clamp_sampler(filter);
    Buf ub = mkvec(uniforms, bytes, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT);
    for (uint32_t i = 0; i < n; i++) {
        VkDescriptorBufferInfo bi = { ub.b, 0, bytes };
        VkDescriptorImageInfo ii = { smp, 0, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL };
        if (b[i].descriptorType == VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER) ii.imageView = pattern_texture((int)b[i].binding).v;
        VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = r.set, .dstBinding = b[i].binding, .descriptorCount = 1,
            .descriptorType = b[i].descriptorType, .pImageInfo = &ii, .pBufferInfo = &bi };
        vkUpdateDescriptorSets(dev, 1, &w, 0, 0);
    }
    return r;
}

static void draw_shader(const char *name, VkPipeline p, const Bound *bound, const VkBuffer *vb, uint32_t nvb)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    const VkDeviceSize zero[2] = { 0, 0 };
    begin();
    begin_pass(&t, 0.1f, 0.2f, 0.3f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p);
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, bound->layout, 0, 1, &bound->set, 0, 0);
    vkCmdBindVertexBuffers(cb, 0, nvb, vb, zero);
    vkCmdDraw(cb, 6, 1, 0, 0);
    finish(&t, name, &rb);
}

static void case_shaders(void)
{
    static const struct { const char *name, *bindings; } list[] = {
        { "ok_branch", "" }, { "ok_derivative", "" }, { "ok_discard", "" }, { "ok_dynu", ".u" }, { "ok_early", "" }, { "ok_flat", "" }, { "ok_fragcoord", "" }, { "ok_loop", "" },
        { "ok_math", "" }, { "ok_provoking", "" }, { "ok_rarr", "" }, { "ok_samplers", "sss" }, { "ok_skip", "" }, { "ok_tex", "s" }, { "ok_ubo", ".u" } };
    static const float corners[6][2] = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, -1 }, { 1, 1 }, { -1, 1 } };
    float tint[16], v[6][8];
    for (int i = 0; i < 16; i++) tint[i] = (float)i * 0.0625f;
    for (int i = 0; i < 6; i++) {
        const float row[8] = { corners[i][0], corners[i][1], corners[i][0] * 0.5f + 0.5f, corners[i][1] * 0.5f + 0.5f, 0.6f, 0.4f, 0.8f, 1.0f };
        memcpy(v[i], row, sizeof row);
    }
    Buf vb = mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    static const VkVertexInputBindingDescription bd = { 0, 32, VK_VERTEX_INPUT_RATE_VERTEX };
    static const VkVertexInputAttributeDescription ad[3] = {
        { 0, 0, VK_FORMAT_R32G32_SFLOAT, 0 }, { 1, 0, VK_FORMAT_R32G32_SFLOAT, 8 }, { 2, 0, VK_FORMAT_R32G32B32A32_SFLOAT, 16 } };
    const VkPipelineVertexInputStateCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .vertexBindingDescriptionCount = 1,
        .pVertexBindingDescriptions = &bd, .vertexAttributeDescriptionCount = 3, .pVertexAttributeDescriptions = ad };
    for (size_t i = 0; i < sizeof list / sizeof list[0]; i++) {
        char fs[64];
        snprintf(fs, sizeof fs, "%s.frag", list[i].name);
        Bound bound = bind_all(list[i].bindings, VK_FILTER_NEAREST, tint, sizeof tint);
        PipeDesc d = { .vs = "varying.vert", .fs = fs, .color = VK_FORMAT_R8G8B8A8_UNORM, .layout = bound.layout, .input = &vi };
        draw_shader(list[i].name, mkpipe(&d), &bound, &vb.b, 1);
    }
}

// ---- lib/fui/gpu_vs.glsl and gpu_fs.glsl of the toolchain, unchanged apart from the Vulkan declarations

typedef struct { float size[2], srcsize[2]; int32_t nspot, pad[3]; float spot[8][4], shape[32][4]; } FuiUniforms;
typedef struct { float box[4], c0[4], c1[4], g[4], p[4], t[4], clip[4], k[4]; } FuiQuad;

#define ALL { 0, 0, W, H }
static const FuiQuad fui_quads[FUI_KINDS] = {
    { ALL, { 200, 80, 40, 180 }, { 0 }, { 5.25f, 4.5f, 50.75f, 40.25f }, { 0 }, { 0 }, { 8, 0, 60, 48 }, { 0 } },
    { { 4, 4, 30, 30 }, { 250, 60, 40, 255 }, { 20, 90, 240, 255 }, { 0 }, { 4, 30 }, { 2, 3, 4, 4 }, ALL, { 1, 1, 1 } },
    { ALL, { 240, 200, 40, 255 }, { 40, 60, 220, 255 }, { 4.5f, 3.25f, 52, 38 }, { 11.5f }, { 0 }, ALL, { 2 } },
    { ALL, { 0, 0, 0, 160 }, { 0 }, { 14, 10, 36, 24 }, { 6, 4, 12 }, { 0 }, ALL, { 3 } },
    { ALL, { 20, 20, 20, 200 }, { 0 }, { 6, 5, 50, 36 }, { 2 }, { 0 }, ALL, { 4 } },
    { { 3, 7, 41, 33 }, { 90, 180, 30, 120 }, { 0 }, { 0 }, { 0 }, { 0 }, ALL, { 5 } },
    { ALL, { 10, 30, 80, 255 }, { 90, 40, 20, 255 }, { 0, 0, W, H }, { 0 }, { 0 }, ALL, { 6 } },
    { { 2, 3, 30, 31 }, { 0, 0, 0, 200 }, { 0 }, { 0 }, { 0 }, { 1, 1, 2, 3 }, ALL, { 7, 1 } },
    { ALL, { 220, 30, 60, 255 }, { 30, 220, 90, 255 }, { 5.5f, 6, 48, 34.5f }, { 12, 3, 0.7f, 0.7f }, { 0 }, ALL, { 8, 1 } },
    { ALL, { 0 }, { 0 }, { 0, 0, W, H }, { 4, 16, 12 }, { 3, 2 }, ALL, { 9 } },
    { { 0, 0, 16, 12 }, { 0 }, { 0 }, { 1, 2 }, { 2, 28, 24 }, { 0 }, ALL, { 10 } },
    { { 2, 2, 28, 28 }, { 0 }, { 0 }, { 0 }, { 3, 26, 26 }, { 2, 2 }, ALL, { 11 } },
    { { 2, 2, 28, 28 }, { 0 }, { 0 }, { 0 }, { 5, 26, 26 }, { 2, 2 }, ALL, { 12 } },
    { { 2, 2, 28, 28 }, { 0 }, { 0 }, { 0 }, { 9, 26, 26 }, { 2, 2 }, ALL, { 13 } },
    { { 2, 2, 28, 28 }, { 0 }, { 0 }, { 0 }, { 12, 26, 26 }, { 2, 2 }, ALL, { 14 } },
    { { 0, 0, TEX, TEX }, { 30, 120, 200, 90 }, { 0 }, { 0 }, { 0 }, { 0 }, ALL, { 15 } },
    { ALL, { 0, 0, 0, 230 }, { 0 }, { 3.5f, 2.25f, 60.5f, 45 }, { 0 }, { 2, 3, 29, 30 }, ALL, { 16 } },
    { ALL, { 200, 100, 50, 255 }, { 0 }, { 0 }, { 4, 3, 10, 1 }, { 0 }, ALL, { 17 } },
};
#undef ALL

static FuiUniforms fui_uniforms(void)
{
    FuiUniforms u = { .size = { W, H }, .srcsize = { TEX, TEX }, .nspot = 2 };
    const float spot[4][4] = { { 20, 16, 0.004f, 0.006f }, { 0.8f, 220, 180, 40 }, { 46, 30, 0.003f, 0.003f }, { 0.6f, 40, 200, 220 } };
    memcpy(u.spot, spot, sizeof spot);
    for (int i = 0; i < 4; i++) {
        const float at[4] = { 14.0f + 11.0f * i, 14.0f + 6.0f * i, 8.0f + i, 7 }, look[4] = { 3.0f + i, 256.0f * (60 * i) + 90, 256.0f * (200 - 50 * i) + 255, 0 };
        memcpy(u.shape[i * 2], at, sizeof at);
        memcpy(u.shape[i * 2 + 1], look, sizeof look);
    }
    return u;
}

static void case_fuikinds(void)
{
    static const float corners[6][2] = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 0 }, { 1, 1 }, { 0, 1 } };
    static const VkVertexInputBindingDescription bd[2] = { { 0, 8, VK_VERTEX_INPUT_RATE_VERTEX }, { 1, sizeof(FuiQuad), VK_VERTEX_INPUT_RATE_INSTANCE } };
    VkVertexInputAttributeDescription ad[9] = { { 0, 0, VK_FORMAT_R32G32_SFLOAT, 0 } };
    for (uint32_t i = 1; i < 9; i++) ad[i] = (VkVertexInputAttributeDescription){ i, 1, VK_FORMAT_R32G32B32A32_SFLOAT, (i - 1) * 16 };
    const VkPipelineVertexInputStateCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .vertexBindingDescriptionCount = 2,
        .pVertexBindingDescriptions = bd, .vertexAttributeDescriptionCount = 9, .pVertexAttributeDescriptions = ad };
    const FuiUniforms u = fui_uniforms();
    Bound bound[2] = { bind_all("usss", VK_FILTER_NEAREST, &u, sizeof u), bind_all("usss", VK_FILTER_LINEAR, &u, sizeof u) };
    PipeDesc d = { .vs = "gpu.vert", .fs = "gpu.frag", .color = VK_FORMAT_R8G8B8A8_UNORM, .blend = 1, .layout = bound[0].layout, .input = &vi };
    VkPipeline p = mkpipe(&d);
    check("pipeline of the whole fUi shader", p != 0);
    Buf corner = mkvec(corners, sizeof corners, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    for (int k = 0; k < FUI_KINDS; k++) {
        char name[32];
        snprintf(name, sizeof name, "fuikind%d", k);
        Buf quad = mkvec(&fui_quads[k], sizeof(FuiQuad), VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        const VkBuffer vb[2] = { corner.b, quad.b };
        draw_shader(name, p, &bound[k == 16], vb, 2);
    }
}
