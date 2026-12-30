// SPDX-License-Identifier: GPL-2.0-only
// tools/vulkan/pushed.h -- descriptors that stand in the command buffer (VK_KHR_push_descriptor): a list, through a template, and what
//   stays of them from draw to draw. Included by draw.c.

enum { PUSHED_STRIDE = 256, PUSHED_BINDINGS = 4 };

typedef struct { VkDescriptorSetLayout ordinary, pushed; VkPipelineLayout lay; } PushedLayout;
typedef struct { VkDescriptorBufferInfo part[2], first, second; VkDescriptorImageInfo tex; } PushedData;

static const VkDescriptorType PUSHED_TYPE[PUSHED_BINDINGS] = { VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER };

static PushedLayout pushed_layout(const VkSampler *sampler)
{
    PushedLayout l;
    VkDescriptorSetLayoutBinding b[PUSHED_BINDINGS];
    for (uint32_t i = 0; i < PUSHED_BINDINGS; i++)
        b[i] = (VkDescriptorSetLayoutBinding){ i, PUSHED_TYPE[i], i == 3 ? 2 : 1, VK_SHADER_STAGE_FRAGMENT_BIT, i == 2 ? sampler : 0 };
    VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_PUSH_DESCRIPTOR_BIT_KHR,
        .bindingCount = PUSHED_BINDINGS, .pBindings = b };
    vkCreateDescriptorSetLayout(dev, &li, 0, &l.pushed);
    mklayout(2, 0, &l.ordinary);
    VkPipelineLayoutCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 2, .pSetLayouts = &l.ordinary };
    vkCreatePipelineLayout(dev, &pi, 0, &l.lay);
    return l;
}

static VkDescriptorUpdateTemplate pushed_template(PushedLayout *l)
{
    const VkDescriptorUpdateTemplateEntry e[] = {
        { 0, 0, 1, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, offsetof(PushedData, first), 0 }, { 1, 0, 1, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, offsetof(PushedData, second), 0 },
        { 3, 0, 2, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, offsetof(PushedData, part), sizeof(VkDescriptorBufferInfo) } };
    VkDescriptorUpdateTemplateCreateInfo ti = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_UPDATE_TEMPLATE_CREATE_INFO, .descriptorUpdateEntryCount = 3, .pDescriptorUpdateEntries = e,
        .templateType = VK_DESCRIPTOR_UPDATE_TEMPLATE_TYPE_PUSH_DESCRIPTORS_KHR, .pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS, .pipelineLayout = l->lay, .set = 1 };
    VkDescriptorUpdateTemplate how = 0;
    check("template for pushes", vkCreateDescriptorUpdateTemplate(dev, &ti, 0, &how) == VK_SUCCESS && how);
    return how;
}

static VkWriteDescriptorSet pushed_write(uint32_t binding, uint32_t count, const VkDescriptorBufferInfo *buffers, const VkDescriptorImageInfo *image)
{
    return (VkWriteDescriptorSet){ .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstBinding = binding, .descriptorCount = count, .descriptorType = PUSHED_TYPE[binding],
        .pBufferInfo = buffers, .pImageInfo = image };
}

static Img pushed_texture(Buf *from)
{
    for (int i = 0; i < 8 * 8 * 4; i++) from->p[i] = (uint8_t)(i * 29 % 200);
    return mkimg(VK_FORMAT_R8G8B8A8_UNORM, 8, 8, VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
}

static void load_texture(Buf *from, Img *tex)
{
    const VkBufferImageCopy c = { .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .imageExtent = { 8, 8, 1 } };
    transition(tex->i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    vkCmdCopyBufferToImage(cb, from->b, tex->i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &c);
    transition(tex->i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
}

static void draw_strip(int i)
{
    set_vp(0, 0, W, H, i * W / 4, 0, W / 4, H);
    vkCmdDraw(cb, 6, 1, 0, 0);
}

static VkDescriptorBufferInfo color_at(Buf *b, int i) { return (VkDescriptorBufferInfo){ b->b, (VkDeviceSize)i * PUSHED_STRIDE, 16 }; }

// four strips: everything pushed, one descriptor replaced, all buffers through the template, another ordinary set
static void pushed_draws(PushedLayout *l, VkDescriptorUpdateTemplate how, Buf *colors, VkDescriptorSet *sets, const VkDescriptorImageInfo *image)
{
    const VkDescriptorBufferInfo at[4] = { color_at(colors, 1), color_at(colors, 2), color_at(colors, 3), color_at(colors, 4) };
    const PushedData data = { .first = at[3], .second = at[0], .part = { at[1], at[2] } };
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, l->lay, 0, 1, &sets[0], 0, 0);
    const VkWriteDescriptorSet all[4] = { pushed_write(0, 1, &at[0], 0), pushed_write(1, 1, &at[1], 0), pushed_write(2, 1, 0, image), pushed_write(3, 2, &at[2], 0) };
    vkCmdPushDescriptorSetKHR(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, l->lay, 1, 4, all);
    draw_strip(0);
    const VkWriteDescriptorSet other = pushed_write(1, 1, &at[3], 0);
    vkCmdPushDescriptorSetKHR(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, l->lay, 1, 1, &other);
    draw_strip(1);
    vkCmdPushDescriptorSetWithTemplateKHR(cb, how, l->lay, 1, &data);
    draw_strip(2);
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, l->lay, 0, 1, &sets[1], 0, 0);
    draw_strip(3);
}

static void case_pushed(void)
{
    static const float quad[] = { -1, -1, 0, 0,  1, -1, 3, 0,  1, 1, 3, 3,  -1, -1, 0, 0,  1, 1, 3, 3,  -1, 1, 0, 3 };
    const VkSamplerCreateInfo sci = { .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE };
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    Buf vb = mkvec(quad, sizeof quad, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    Buf colors = mkbuf(5 * PUSHED_STRIDE, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT), pixels = mkbuf(8 * 8 * 4, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    for (int i = 0; i < 5; i++) for (int c = 0; c < 4; c++) ((float *)(colors.p + i * PUSHED_STRIDE))[c] = (float)((i * 5 + c * 3) % 8) / 8.0f * (i ? 1.0f : 0.25f);
    Img tex = pushed_texture(&pixels);
    VkSampler sampler = 0;
    vkCreateSampler(dev, &sci, 0, &sampler);
    PushedLayout l = pushed_layout(&sampler);
    VkDescriptorUpdateTemplate how = pushed_template(&l);
    VkDescriptorSet sets[2] = { mkset(l.ordinary, 2, 0, 0, colors.b, 0, 16), mkset(l.ordinary, 2, 0, 0, colors.b, 2 * PUSHED_STRIDE, 16) };
    PipeDesc d = { "quad.vert", "pushed.frag", t.fmt, VK_FORMAT_UNDEFINED, 0, 0, 2, 16, { VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32_SFLOAT }, { 0, 8 }, l.lay };
    VkPipeline p = mkpipe(&d);
    check("pipeline pushed", p != 0);
    const VkDescriptorImageInfo image = { 0, tex.v, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL };
    const VkDeviceSize off = 0;
    begin();
    load_texture(&pixels, &tex);
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p);
    vkCmdBindVertexBuffers(cb, 0, 1, &vb.b, &off);
    pushed_draws(&l, how, &colors, sets, &image);
    finish(&t, "pushed", &rb);
}
