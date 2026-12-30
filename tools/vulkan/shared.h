// tools/vulkan/shared.h -- a picture of draws that have nearly everything in common: between two of them at most one thing changes, and
//   some of it changes back. A driver that lets draws share their state must notice each. Included by draw.c.

enum { TILES_X = 4, TILES_Y = 4, UBO_STRIDE = 256 };

static Buf tile_corners(void)
{
    float v[TILES_X * TILES_Y][6][6];
    for (int i = 0; i < TILES_X * TILES_Y; i++) {
        float x0 = -0.95f + 0.5f * (i % TILES_X), y0 = -0.95f + 0.5f * (i / TILES_X), x1 = x0 + 0.4f, y1 = y0 + 0.4f;
        float q[6][2] = { { x0, y0 }, { x1, y0 }, { x1, y1 }, { x0, y0 }, { x1, y1 }, { x0, y1 } };
        for (int k = 0; k < 6; k++) {
            float corner[6] = { q[k][0], q[k][1], 1.0f, k * 0.2f, 1.0f - i * 0.05f, 0.5f };
            memcpy(v[i][k], corner, sizeof corner);
        }
    }
    return mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
}

static Buf tints(void)
{
    static const float tint[2][4] = { { 1, 1, 1, 1 }, { 0.3f, 1, 0.6f, 0.8f } };
    Buf b = mkbuf(UBO_STRIDE * 2, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT);
    for (int i = 0; i < 2; i++) memcpy(b.p + i * UBO_STRIDE, tint[i], sizeof tint[i]);
    return b;
}

typedef struct { VkPipeline plain, mixing; VkPipelineLayout layout; VkDescriptorSet set; Buf corners; } Shared;

static void use_tint(const Shared *s, uint32_t number)
{
    uint32_t at = number * UBO_STRIDE;
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s->layout, 0, 1, &s->set, 1, &at);
}

static void use_corners(const Shared *s, int tile)
{
    VkDeviceSize at = (VkDeviceSize)tile * 6 * 6 * sizeof(float);
    vkCmdBindVertexBuffers(cb, 0, 1, &s->corners.b, &at);
}

static void push_at(const Shared *s, uint32_t at, float value) { vkCmdPushConstants(cb, s->layout, VK_SHADER_STAGE_FRAGMENT_BIT, at, 4, &value); }

static void clear_corner(void)
{
    VkClearAttachment color = { .aspectMask = VK_IMAGE_ASPECT_COLOR_BIT, .clearValue.color.float32 = { 0.2f, 0.1f, 0.4f, 1.0f } };
    VkClearRect where = { { { W - 12, H - 9 }, { 12, 9 } }, 0, 1 };
    vkCmdClearAttachments(cb, 1, &color, 1, &where);
}

// what changes in front of a tile; the tiles left out only differ in their corners
static void change(const Shared *s, int tile)
{
    if (tile == 2) push_at(s, 4, 0.4f);
    if (tile == 4) use_tint(s, 1);
    if (tile == 5) set_vp(0, 0, W, H, 0, 0, W / 2 - 5, H);
    if (tile == 6) set_vp(0, 0, W, H, 0, 0, W, H);
    if (tile == 7) set_vp(3, 2, W, H, 0, 0, W, H);
    if (tile == 8) vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s->mixing);
    if (tile == 10) { vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s->plain); use_tint(s, 0); }
    if (tile == 12) use_corners(s, 1);
    if (tile == 13) use_corners(s, 0);
    if (tile == 14) push_at(s, 4, 1.0f);
    if (tile == 15) clear_corner();
}

static void case_shared(void)
{
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout dsl;
    Shared s = { .layout = mklayout(3, 16, &dsl), .corners = tile_corners() };
    PipeDesc d = { "ubo.vert", "ubo.frag", t.fmt, VK_FORMAT_UNDEFINED, 0, 0, 2, 24, { VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT }, { 0, 8 }, s.layout };
    s.plain = mkpipe(&d);
    d.blend = 1;
    s.mixing = mkpipe(&d);
    check("pipelines shared", s.plain && s.mixing);
    s.set = mkset(dsl, 3, 0, 0, tints().b, 0, 16);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    static const float white[4] = { 1, 1, 1, 1 };
    begin();
    begin_pass(&t, 0.0f, 0.3f, 0.0f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s.plain);
    vkCmdPushConstants(cb, s.layout, VK_SHADER_STAGE_FRAGMENT_BIT, 0, sizeof white, white);
    set_vp(0, 0, W, H, 0, 0, W, H);
    use_tint(&s, 0);
    use_corners(&s, 0);
    for (int tile = 0; tile < TILES_X * TILES_Y; tile++) {
        change(&s, tile);
        vkCmdDraw(cb, 6, 1, tile * 6, 0);
    }
    finish(&t, "shared", &rb);
}
