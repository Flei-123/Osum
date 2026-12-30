// tools/vulkan/legacy.h -- pictures of what OpenGL needs from Vulkan: large points, the last vertex of a primitive as the one that counts, logic
//   operations, instances that share a value, indices of one byte, borders of any color, samples that run on their own. Included by draw.c.

static const VkPipelineRasterizationProvokingVertexStateCreateInfoEXT LAST_PROVOKES = {
    .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_PROVOKING_VERTEX_STATE_CREATE_INFO_EXT, .provokingVertexMode = VK_PROVOKING_VERTEX_MODE_LAST_VERTEX_EXT };

static Buf legacy_begin(Target *t, Buf vertices)
{
    const VkDeviceSize off = 0;
    *t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    begin();
    begin_pass(t, 0.2f, 0.4f, 0.1f, 1.0f);
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindVertexBuffers(cb, 0, 1, &vertices.b, &off);
    return mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
}

static PipeDesc legacy_desc(const char *vs, const char *fs)
{
    VkDescriptorSetLayout none;
    return (PipeDesc){ vs, fs, VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_UNDEFINED, 0, 0, 2, 24, { VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT }, { 0, 8 }, mklayout(0, 0, &none) };
}

static void legacy_use(const PipeDesc *d)
{
    const VkPipeline p = mkpipe(d);
    check("pipeline for old habits", p != 0);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p);
}

// the last one reaches over the edge of the picture
static void case_sprites(void)
{
    static const float v[5][6] = { { -0.6f, -0.4f, 1, 0, 0.2f, 13 }, { 0.1f, 0.3f, 0.8f, 0, 0.9f, 22.5f }, { 0.7f, -0.6f, 0.9f, 0, 0.5f, 1 }, { 0.5f, -0.5f, 1, 0, 0, 6 }, { -0.95f, 0.85f, 1, 0, 1, 17 } };
    Target t;
    PipeDesc d = legacy_desc("sprite.vert", "sprite.frag");
    d.topology = 1 + VK_PRIMITIVE_TOPOLOGY_POINT_LIST;
    Buf rb = legacy_begin(&t, mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT));
    legacy_use(&d);
    vkCmdDraw(cb, 5, 1, 0, 0);
    finish(&t, "sprites", &rb);
}

static void case_last_vertex(void)
{
    static const VkPrimitiveTopology shapes[4] = { VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP, VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN, VK_PRIMITIVE_TOPOLOGY_LINE_STRIP };
    static const float fan[6][2] = { { 0, 0 }, { 0.22f, 0.34f }, { -0.17f, 0.36f }, { -0.4f, 0.06f }, { -0.26f, -0.3f }, { 0.11f, -0.38f } };
    float v[24][8] = { { 0 } };
    for (int i = 0; i < 24; i++) {
        const int k = i % 6, shape = i / 6;
        const float x = (float)(shape % 2) - 0.5f, y = (float)(shape / 2) - 0.5f;
        v[i][0] = x + (shape == 2 ? fan[k][0] : -0.4f + 0.15f * (float)k);
        v[i][1] = y + (shape == 2 ? fan[k][1] : k % 2 ? 0.35f : -0.35f);
        v[i][2] = 0.18f * (float)k;
        v[i][3] = 1.0f - 0.15f * (float)k;
    }
    Target t;
    Buf rb = legacy_begin(&t, mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT));
    PipeDesc d = legacy_desc("varying.vert", "corner.frag");
    const VkVertexInputBindingDescription b = { 0, 32, VK_VERTEX_INPUT_RATE_VERTEX };
    const VkVertexInputAttributeDescription a[3] = { { 0, 0, VK_FORMAT_R32G32_SFLOAT, 0 }, { 1, 0, VK_FORMAT_R32G32_SFLOAT, 8 }, { 2, 0, VK_FORMAT_R32G32B32A32_SFLOAT, 16 } };
    const VkPipelineVertexInputStateCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .vertexBindingDescriptionCount = 1, .pVertexBindingDescriptions = &b,
        .vertexAttributeDescriptionCount = 3, .pVertexAttributeDescriptions = a };
    d.input = &vi;
    d.raster = &LAST_PROVOKES;
    for (int k = 0; k < 4; k++) {
        d.topology = 1 + shapes[k];
        legacy_use(&d);
        vkCmdDraw(cb, 6, 1, 6 * k, 0);
    }
    finish(&t, "last_vertex", &rb);
}

// every triangle has one color without a remainder: a step of rounding could change any bit of the result
static void case_logic(void)
{
    static const VkLogicOp how[4] = { VK_LOGIC_OP_XOR, VK_LOGIC_OP_AND_REVERSE, VK_LOGIC_OP_EQUIVALENT, VK_LOGIC_OP_OR_INVERTED };
    float v[4][3][6];
    for (int k = 0; k < 4; k++) for (int c = 0; c < 3; c++) {
        const float p[6] = { -1.0f + 0.45f * (float)k + (c == 1 ? 0.6f : 0), c == 2 ? 0.9f : -0.8f, (float)(51 * k + 20) / 255, (float)(230 - 51 * k) / 255, 127.0f / 255, (float)(63 * (k + 1)) / 255 };
        memcpy(v[k][c], p, sizeof p);
    }
    Target t;
    Buf rb = legacy_begin(&t, mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT));
    PipeDesc d = legacy_desc("tri.vert", "tri.frag");
    for (int k = 0; k < 4; k++) {
        d.logic = 1 + how[k];
        legacy_use(&d);
        vkCmdDraw(cb, 3, 1, 3 * k, 0);
    }
    finish(&t, "logic", &rb);
}

// Two instances share a place, all of them one color; the indices are bytes, one of which starts the strip again.
static void case_shared_values(void)
{
    static const float shape[5][2] = { { -0.2f, -0.2f }, { 0.2f, -0.2f }, { -0.2f, 0.2f }, { 0.2f, 0.25f }, { 0.0f, 0.5f } }, colors[2][4] = { { 9, 9, 9, 9 }, { 0.9f, 0.7f, 0.1f, 1 } };
    static const float places[3][2] = { { -0.6f, -0.5f }, { 0.1f, 0.2f }, { 0.7f, -0.6f } };
    static const uint8_t order[] = { 77, 0, 1, 2, 255, 2, 3, 4 };
    const VkVertexInputBindingDescription b[3] = { { 0, 8, VK_VERTEX_INPUT_RATE_VERTEX }, { 1, 8, VK_VERTEX_INPUT_RATE_INSTANCE }, { 2, 16, VK_VERTEX_INPUT_RATE_INSTANCE } };
    const VkVertexInputAttributeDescription a[3] = { { 0, 0, VK_FORMAT_R32G32_SFLOAT, 0 }, { 1, 1, VK_FORMAT_R32G32_SFLOAT, 0 }, { 2, 2, VK_FORMAT_R32G32B32A32_SFLOAT, 0 } };
    const VkVertexInputBindingDivisorDescriptionEXT shared[2] = { { 1, 2 }, { 2, 0 } };
    const VkPipelineVertexInputDivisorStateCreateInfoEXT di = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_DIVISOR_STATE_CREATE_INFO_EXT, .vertexBindingDivisorCount = 2, .pVertexBindingDivisors = shared };
    const VkPipelineVertexInputStateCreateInfo vi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO, .pNext = &di, .vertexBindingDescriptionCount = 3, .pVertexBindingDescriptions = b,
        .vertexAttributeDescriptionCount = 3, .pVertexAttributeDescriptions = a };
    PipeDesc d = legacy_desc("inst.vert", "inst.frag");
    d.input = &vi;
    d.topology = 1 + VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP;
    d.restart = 1;
    Buf vb = mkvec(shape, sizeof shape, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT), ib = mkvec(order, sizeof order, VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
    const VkBuffer all[3] = { vb.b, mkvec(places, sizeof places, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT).b, mkvec(colors, sizeof colors, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT).b };
    const VkDeviceSize offs[3] = { 0, 0, 16 };
    Target t;
    Buf rb = legacy_begin(&t, vb);
    legacy_use(&d);
    vkCmdBindVertexBuffers(cb, 0, 3, all, offs);
    vkCmdBindIndexBuffer(cb, ib.b, 1, VK_INDEX_TYPE_UINT8_EXT);
    vkCmdDrawIndexed(cb, 7, 5, 0, 0, 0);
    finish(&t, "shared_values", &rb);
}

static void case_border(void)
{
    const VkSamplerCustomBorderColorCreateInfoEXT own = { .sType = VK_STRUCTURE_TYPE_SAMPLER_CUSTOM_BORDER_COLOR_CREATE_INFO_EXT, .customBorderColor = { { 0.8f, 0.35f, 0.1f, 0.6f } }, .format = VK_FORMAT_R8G8B8A8_UNORM };
    const VkSamplerCreateInfo si = { .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .pNext = &own, .magFilter = VK_FILTER_LINEAR, .minFilter = VK_FILTER_LINEAR, .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER,
        .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER, .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER, .borderColor = VK_BORDER_COLOR_FLOAT_CUSTOM_EXT };
    VkSampler s = 0;
    check("sampler with its own border", vkCreateSampler(dev, &si, 0, &s) == VK_SUCCESS);
    show_shape("border", "border.frag", (Shape){ VK_FORMAT_R8G8B8A8_UNORM, 8, 8, 1, 1, 1, VK_IMAGE_VIEW_TYPE_2D }, s);
}

// lavapipe only comes near the places when seen steeply, so w differs little
static void case_places(void)
{
    static const float v[2][3][7] = { { { -0.9f, -0.8f, 1, 0, 0, 0, 1 }, { 0.8f, -0.6f, 1.15f, 1, 0, 0, 1 }, { -0.3f, 0.9f, 1.08f, 0, 1, 0, 1 } }, { { 0.9f, 0.9f, 1, 0, 1, 0, 1 }, { 0.2f, 0.7f, 1, 1, 0, 0, 1 }, { 0.85f, -0.3f, 1, 0, 0, 0, 1 } } };
    if (!has_samples()) {
        printf("VK skip places\n");
        return;
    }
    SampleTargets s = samples_targets();
    PipeDesc d = legacy_desc("tilted.vert", "places.frag");
    d.stride = 28;
    d.afmt[0] = VK_FORMAT_R32G32B32_SFLOAT;
    d.aoff[1] = 12;
    d.samples = SAMPLES;
    d.depth = VK_FORMAT_D32_SFLOAT;
    Buf vb = mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    const VkDeviceSize off = 0;
    begin();
    transition(s.one.color.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    g_mixed = s.one.color.v;
    begin_pass(&s.many, 0.1f, 0.2f, 0.3f, 1.0f);
    g_mixed = 0;
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindVertexBuffers(cb, 0, 1, &vb.b, &off);
    legacy_use(&d);
    vkCmdDraw(cb, 6, 1, 0, 0);
    finish(&s.one, "places", &rb);
}

static void case_legacy(void)
{
    case_sprites();
    case_last_vertex();
    case_logic();
    case_shared_values();
    case_border();
    case_places();
}
