// SPDX-License-Identifier: GPL-2.0-only
// tools/vulkan/repeats.h -- a long run of draws that differ only in pushed uniforms or numbers (lib/vulkan/intel/repeats.fi), broken up by
//   everything such a run has to notice. So many of them that one submission leaves in several pieces. Included by draw.c.

enum { REPEATS_COLUMNS = 32, REPEATS_ROWS = H, REPEATS_KINDS = 16 };

// The boxes are strips of the vertices 0 to 3; the vertices from 4 on lie two boxes lower.
static const uint16_t REPEATS_INDICES[] = { 0, 1, 2, 3, 3, 2, 1, 0 };

static void repeats_push_tint(Boxes *s, int i)
{
    const VkDescriptorBufferInfo tint = { s->uniforms.b, ((VkDeviceSize)i * 2 + 1) * BOX_STRIDE, 16 };
    const VkWriteDescriptorSet w = { .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstBinding = 1, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .pBufferInfo = &tint };
    vkCmdPushDescriptorSetKHR(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s->lay, 0, 1, &w);
}

static void repeats_draw(Boxes *s, int i)
{
    const int kind = i % REPEATS_KINDS;
    if (kind == 11) repeats_push_tint(s, i); else push_box(s, i);
    if (kind == 12) set_vp(0, 0, W, H, 0, 0, W - 1, H);
    if (kind == 13) set_vp(0, 0, W, H, 0, 0, W, H);
    if (kind == 14) vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s->pipe);
    if (kind == 15) push_box(s, i - 1);
    if (kind == 3 || kind == 4) vkCmdDrawIndexed(cb, 4, 1, 0, 0, 0);
    else if (kind == 5) vkCmdDrawIndexed(cb, 4, 1, 4, 4, 0);
    else vkCmdDraw(cb, kind == 9 ? 0 : 4, kind == 10 ? 0 : 1, kind == 7 ? 4 : 0, 0);
}

static void case_repeats(void)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    Buf indices = mkvec(REPEATS_INDICES, sizeof REPEATS_INDICES, VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
    Boxes s = boxes_new(t.fmt, REPEATS_COLUMNS, REPEATS_ROWS, 2.0f / REPEATS_COLUMNS, 2.0f / REPEATS_ROWS);
    check("pipeline repeats", s.pipe != 0);
    begin();
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s.pipe);
    vkCmdBindIndexBuffer(cb, indices.b, 0, VK_INDEX_TYPE_UINT16);
    set_vp(0, 0, W, H, 0, 0, W, H);
    for (int i = 0; i < REPEATS_COLUMNS * REPEATS_ROWS; i++) repeats_draw(&s, i);
    finish(&t, "repeats", &rb);
}
