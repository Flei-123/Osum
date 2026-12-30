// tools/vulkan/kernels.h -- pictures made by compute shaders: specialization constants, dispatches that depend on each other, draws between
//   dispatches. Included by draw.c.

typedef struct { VkPipeline pipe; VkPipelineLayout layout; VkDescriptorSet set; } Kernel;

static Kernel mkkernel(const char *name, const VkSpecializationInfo *constants, const Buf *out, const Buf *in)
{
    Kernel k;
    VkDescriptorSetLayoutBinding b[2] = { { 0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, 0 }, { 1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, 0 } };
    VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = 2, .pBindings = b };
    VkDescriptorSetLayout dsl;
    vkCreateDescriptorSetLayout(dev, &li, 0, &dsl);
    VkPushConstantRange pr = { VK_SHADER_STAGE_COMPUTE_BIT, 0, 8 };
    VkPipelineLayoutCreateInfo pl = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &dsl, .pushConstantRangeCount = 1, .pPushConstantRanges = &pr };
    vkCreatePipelineLayout(dev, &pl, 0, &k.layout);
    VkComputePipelineCreateInfo ci = { .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, .flags = VK_PIPELINE_CREATE_DISPATCH_BASE_BIT, .layout = k.layout,
        .stage = { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = load_shader(name), .pName = "main", .pSpecializationInfo = constants } };
    char label[64];
    snprintf(label, sizeof label, "%s pipeline", name);
    check(label, vkCreateComputePipelines(dev, 0, 1, &ci, 0, &k.pipe) == VK_SUCCESS && k.pipe);
    VkDescriptorPoolSize ps = { VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 2 };
    VkDescriptorPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &ps };
    VkDescriptorPool pool;
    vkCreateDescriptorPool(dev, &pi, 0, &pool);
    VkDescriptorSetAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = &dsl };
    vkAllocateDescriptorSets(dev, &ai, &k.set);
    VkDescriptorBufferInfo bi[2] = { { out->b, 0, VK_WHOLE_SIZE }, { in->b, 0, VK_WHOLE_SIZE } };
    VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = k.set, .descriptorCount = 2, .descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, .pBufferInfo = bi };
    vkUpdateDescriptorSets(dev, 1, &w, 0, 0);
    return k;
}

static void use_kernel(const Kernel *k, uint32_t a, uint32_t b)
{
    uint32_t push[2] = { a, b };
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, k->pipe);
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, k->layout, 0, 1, &k->set, 0, 0);
    vkCmdPushConstants(cb, k->layout, VK_SHADER_STAGE_COMPUTE_BIT, 0, sizeof push, push);
}

static void after_writes(void)
{
    VkMemoryBarrier b = { .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT, .dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT };
    vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &b, 0, 0, 0, 0);
}

static void submit_kernels(const char *name)
{
    after_writes();
    char label[64];
    snprintf(label, sizeof label, "draw %s submits", name);
    check(label, submit_wait());
}

typedef struct { uint32_t x, y, step; float scale; VkBool32 invert; } GridConstants;

static Kernel grid_kernel(const GridConstants *c, const Buf *out)
{
    static const VkSpecializationMapEntry map[5] = { { 0, 0, 4 }, { 1, 4, 4 }, { 2, 8, 4 }, { 3, 12, 4 }, { 4, 16, 4 } };
    VkSpecializationInfo info = { 5, map, sizeof *c, c };
    return mkkernel("grid.comp", &info, out, out);
}

// Workgroups of 16x8, then 7x3 further down, started in the middle of the numbering and with their count read from a buffer.
static void case_grid(Buf *grid)
{
    GridConstants wide = { 16, 8, 5, 1.5f, VK_TRUE }, odd = { 7, 3, 9, 0.25f, VK_FALSE };
    Kernel a = grid_kernel(&wide, grid), b = grid_kernel(&odd, grid);
    const uint32_t count[4] = { 0, 4, 2, 1 };
    Buf indirect = mkvec(count, sizeof count, VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT);
    begin();
    use_kernel(&a, W, 11);
    vkCmdDispatch(cb, W / 16, 1, 4);
    after_writes();
    vkCmdDispatchIndirect(cb, indirect.b, 4);
    after_writes();
    use_kernel(&b, W, 40);
    vkCmdDispatchBase(cb, 2, 11, 0, 7, 5, 1);
    submit_kernels("grid");
    write_picture("grid", grid->p, 0);
}

static void case_blur(const Buf *grid)
{
    Buf half = mkbuf(W * H * 4, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT), result = mkbuf(W * H * 4, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT);
    Kernel first = mkkernel("blur.comp", 0, &half, grid), second = mkkernel("blur.comp", 0, &result, &half);
    begin();
    use_kernel(&first, W, H);
    vkCmdDispatch(cb, (W + 4) / 5, (H + 2) / 3, 1);
    after_writes();
    use_kernel(&second, W, H);
    vkCmdDispatch(cb, (W + 4) / 5, (H + 2) / 3, 1);
    submit_kernels("blur");
    write_picture("blur", result.p, 0);
}

// draw, dispatch that makes vertices, draw with them
static void case_verts(const Buf *grid)
{
    Buf made = mkbuf(3 * 24, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    Buf given = mkvec(tri_data, sizeof tri_data, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    Kernel k = mkkernel("verts.comp", 0, &made, grid);
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout dsl;
    PipeDesc d = { "tri.vert", "tri.frag", t.fmt, VK_FORMAT_UNDEFINED, 0, 0, 2, 24, { VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT }, { 0, 8 }, mklayout(0, 0, &dsl) };
    VkPipeline pipe = mkpipe(&d);
    begin();
    for (int pass = 0; pass < 2; pass++) {
        VkDeviceSize off = 0;
        g_keep = pass ? 2 : 0;
        begin_pass(&t, 0.1f, 0.2f, 0.3f, 1.0f);
        vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe);
        set_vp(0, 0, W, H, pass ? W / 3 : 0, 0, pass ? W - W / 3 : W, H);
        vkCmdBindVertexBuffers(cb, 0, 1, pass ? &made.b : &given.b, &off);
        vkCmdDraw(cb, 3, 1, 0, 0);
        if (pass) break;
        vkCmdEndRendering(cb);
        use_kernel(&k, 0, 0);
        vkCmdDispatch(cb, 3, 1, 1);
        after_writes();
    }
    g_keep = 0;
    finish(&t, "verts", &rb);
}

static void case_kernels(void)
{
    Buf grid = mkbuf(W * H * 4, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT);
    case_grid(&grid);
    case_blur(&grid);
    case_verts(&grid);
}
