// tools/vulkan/cleared.h -- targets that are large enough for a GPU to only note what a clear did to them. Whoever comes next must see the
//   pixels all the same: a shader, a copy to an image, a copy to memory, the next pass. Included by draw.c.

enum { LARGE_W = 320, LARGE_H = 200, FROM_X = 200, FROM_Y = 100 }; // the part that is copied: background and an edge of a triangle

typedef struct { Target t; VkPipeline pipe; Buf corners; } Large;

static const float LARGE_CLEAR[4] = { 0.25f, 0.75f, 0.125f, 1.0f }; // 16 bit floats hold them as well

static Large large_new(VkFormat format)
{
    static const float v[] = {
        -0.9f, -0.8f, 0.3f, 1, 0, 0, 1,   0.7f, -0.8f, 0.3f, 1, 0, 0, 1,   -0.1f, 0.8f, 0.3f, 1, 0, 0, 1,
        -0.7f, -0.8f, 0.7f, 0, 1, 0, 1,   0.9f, -0.8f, 0.7f, 0, 1, 0, 1,   0.1f, 0.8f, 0.7f, 0, 1, 0, 1 };
    const VkImageUsageFlags read = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    VkDescriptorSetLayout none;
    PipeDesc d = { "depth.vert", "tri.frag", format, VK_FORMAT_D32_SFLOAT, 0, 1, 2, 28, { VK_FORMAT_R32G32B32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT }, { 0, 12 }, mklayout(0, 0, &none) };
    Large l = { .t = { .fmt = format }, .pipe = mkpipe(&d), .corners = mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT) };
    l.t.color = mkimg(format, LARGE_W, LARGE_H, VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | read, VK_IMAGE_ASPECT_COLOR_BIT);
    l.t.depth = mkimg(VK_FORMAT_D32_SFLOAT, LARGE_W, LARGE_H, VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | read, VK_IMAGE_ASPECT_DEPTH_BIT);
    check("pipeline of a large target", l.pipe != 0);
    return l;
}

// one of the two triangles
static void large_pass(Large *l, uint32_t triangle)
{
    const int all[4] = { 0, 0, LARGE_W, LARGE_H }, before[4] = { g_area[0], g_area[1], g_area[2], g_area[3] };
    VkDeviceSize off = 0;
    memcpy(g_area, all, sizeof all);
    begin_pass(&l->t, LARGE_CLEAR[0], LARGE_CLEAR[1], LARGE_CLEAR[2], LARGE_CLEAR[3]);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, l->pipe);
    set_vp(0, 0, LARGE_W, LARGE_H, 0, 0, LARGE_W, LARGE_H);
    vkCmdBindVertexBuffers(cb, 0, 1, &l->corners.b, &off);
    vkCmdDraw(cb, 3, 1, triangle * 3, 0);
    vkCmdEndRendering(cb);
    memcpy(g_area, before, sizeof before);
}

static void large_color(Large *l, VkImageLayout from, VkImageLayout to) { transition(l->t.color.i, VK_IMAGE_ASPECT_COLOR_BIT, from, to); }

static void large_read(const char *name, VkFormat format)
{
    Large l = large_new(format);
    begin();
    large_pass(&l, 0);
    large_color(&l, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    show(name, "large.frag", &l.t.color, mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, 0.0f, 0));
}

static void large_depth(const char *name)
{
    Large l = large_new(VK_FORMAT_R8G8B8A8_UNORM);
    begin();
    large_pass(&l, 0);
    transition(l.t.depth.i, VK_IMAGE_ASPECT_DEPTH_BIT, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    show(name, "shadow.frag", &l.t.depth, mksampler(VK_FILTER_NEAREST, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, 0.0f, 1));
}

// The color of the first pass goes to memory, then a second pass draws on top of it. again: the picture is what is there afterwards
static void large_bytes(const char *name, VkFormat format, int again)
{
    const VkBufferImageCopy part = { .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .imageOffset = { FROM_X, FROM_Y, 0 }, .imageExtent = { W, H, 1 } };
    Large l = large_new(format);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    for (int pass = 0; pass <= again; pass++) {
        g_keep = pass * 2;
        large_pass(&l, (uint32_t)pass);
        large_color(&l, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
        vkCmdCopyImageToBuffer(cb, l.t.color.i, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, rb.b, 1, &part);
        large_color(&l, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
    }
    g_keep = 0;
    char label[128];
    snprintf(label, sizeof label, "draw %s submits", name);
    check(label, submit_wait());
    write_picture(name, rb.p, format == VK_FORMAT_B8G8R8A8_UNORM);
}

static void large_copied(const char *name, VkFormat format)
{
    const VkImageCopy part = { .srcSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .srcOffset = { FROM_X, FROM_Y, 0 }, .dstSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .extent = { W, H, 1 } };
    Large l = large_new(format);
    Target small = { .color = mkimg(format, W, H, VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT, VK_IMAGE_ASPECT_COLOR_BIT), .fmt = format };
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    large_pass(&l, 1);
    large_color(&l, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
    transition(small.color.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    vkCmdCopyImage(cb, l.t.color.i, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, small.color.i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &part);
    readback(&small, name, &rb, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
}

static void case_cleared(void)
{
    large_read("cleared_read", VK_FORMAT_R8G8B8A8_UNORM);
    large_read("cleared_read_half", VK_FORMAT_R16G16B16A16_SFLOAT);
    large_depth("cleared_depth");
    large_bytes("cleared_bytes", VK_FORMAT_B8G8R8A8_UNORM, 0);
    large_bytes("cleared_again", VK_FORMAT_R8G8B8A8_UNORM, 1);
    large_copied("cleared_copied", VK_FORMAT_R8G8B8A8_UNORM);
}
