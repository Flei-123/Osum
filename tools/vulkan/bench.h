/* tools/vulkan/bench.h -- frame times of draw.c built with -DDRAW_BENCH: one line per scene, "VK bench <scene> <median ms>",
 * or "VK lost <scene>" when the driver gave up on it (OSUM_VULKAN=gpu and a draw the GPU cannot take). */
enum { FRAMES = 15, SPRITES = 20000, LAYERS = 6 };

typedef struct { const char *name, *vs, *fs; VkFormat second; int blend, depth, texture, draws; const float *data; uint32_t vertices; } BenchScene;

static int by_value(const void *a, const void *b)
{
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static void report(const char *name, double *ms)
{
    qsort(ms, FRAMES, sizeof ms[0], by_value);
    printf("VK bench %s %.3f\n", name, ms[FRAMES / 2]);
}

static VkDescriptorSet bench_texture(VkDescriptorSetLayout dsl, VkFilter filter)
{
    enum { N = 256 };
    static uint32_t texels[N * N];
    for (int i = 0; i < N * N; i++) texels[i] = 0xFF000000u | (uint32_t)(i * 2654435761u >> 8);
    Img tex = mkimg(VK_FORMAT_R8G8B8A8_UNORM, N, N, VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
    Buf tb = mkvec(texels, sizeof texels, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    VkSamplerCreateInfo sci = { .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = filter, .minFilter = filter };
    VkSampler smp = 0;
    vkCreateSampler(dev, &sci, 0, &smp);
    begin();
    transition(tex.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    VkBufferImageCopy c = { .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .imageExtent = { N, N, 1 } };
    vkCmdCopyBufferToImage(cb, tb.b, tex.i, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &c);
    transition(tex.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
    submit_wait();
    return mkset(dsl, 1, tex.v, smp, 0, 0, 0);
}

static void bench_scene(const BenchScene *s)
{
    Target t = mktarget(VK_FORMAT_B8G8R8A8_UNORM, s->depth);
    VkDescriptorSetLayout dsl;
    VkPipelineLayout lay = mklayout(s->texture ? 1 : 0, 0, &dsl);
    uint32_t stride = s->second == VK_FORMAT_R32G32_SFLOAT ? 16 : 24;
    PipeDesc d = { s->vs, s->fs, t.fmt, s->depth ? VK_FORMAT_D32_SFLOAT : VK_FORMAT_UNDEFINED, s->blend, s->depth, 2, (int)stride, { VK_FORMAT_R32G32_SFLOAT, s->second }, { 0, 8 }, lay };
    VkPipeline p = mkpipe(&d);
    Buf vb = mkvec(s->data, s->vertices * stride, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    VkDescriptorSet set = s->texture ? bench_texture(dsl, s->texture == 2 ? VK_FILTER_LINEAR : VK_FILTER_NEAREST) : 0;
    double ms[FRAMES];
    for (int f = -2; f < FRAMES; f++) {
        double t0 = now_ms();
        begin();
        begin_pass(&t, 0, 0, 0, 1);
        vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, p);
        if (set) vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, lay, 0, 1, &set, 0, 0);
        set_vp(0, 0, W, H, 0, 0, W, H);
        VkDeviceSize off = 0;
        vkCmdBindVertexBuffers(cb, 0, 1, &vb.b, &off);
        for (int k = 0; k < s->draws; k++) vkCmdDraw(cb, s->vertices, 1, 0, 0);
        vkCmdEndRendering(cb);
        if (!submit_wait()) { printf("VK lost %s\n", s->name); return; }
        if (f >= 0) ms[f] = now_ms() - t0;
    }
    report(s->name, ms);
}

#include "boxes.h"
#include "bench_pushes.h"

static void run_bench(void)
{
    static const float full_color[] = { -1, -1, 1, 0, 0, .5f,  1, -1, 0, 1, 0, .5f,  1, 1, 0, 0, 1, .5f,  -1, -1, 1, 0, 0, .5f,  1, 1, 0, 0, 1, .5f,  -1, 1, 1, 1, 0, .5f };
    static const float full_uv[] = { -1, -1, 0, 0,  1, -1, 5, 0,  1, 1, 5, 3,  -1, -1, 0, 0,  1, 1, 5, 3,  -1, 1, 0, 3 };
    static float small[SPRITES * 18];
    uint32_t seed = 1;
    for (int i = 0; i < SPRITES; i++) {
        float x = 0, y = 0;
        for (int c = 0; c < 3; c++) {
            float r[2];
            for (int k = 0; k < 2; k++) { seed = seed * 1664525u + 1013904223u; r[k] = (float)(seed >> 8) / 16777216.0f; }
            if (c == 0) { x = r[0] * 2 - 1; y = r[1] * 2 - 1; }
            float *v = small + i * 18 + c * 6;
            v[0] = c ? x + (r[0] - .5f) * 24 / W : x; v[1] = c ? y + (r[1] - .5f) * 24 / H : y;
            v[2] = r[0]; v[3] = r[1]; v[4] = 1; v[5] = 1;
        }
    }
    const VkFormat color = VK_FORMAT_R32G32B32A32_SFLOAT, uv = VK_FORMAT_R32G32_SFLOAT;
    const BenchScene scenes[] = {
        { "clear", "tri.vert", "tri.frag", color, 0, 0, 0, 0, full_color, 6 },
        { "gradient", "tri.vert", "tri.frag", color, 0, 0, 0, 1, full_color, 6 },
        { "blend6", "tri.vert", "tri.frag", color, 1, 0, 0, LAYERS, full_color, 6 },
        { "nearest", "quad.vert", "quad.frag", uv, 0, 0, 1, 1, full_uv, 6 },
        { "linear", "quad.vert", "quad.frag", uv, 0, 0, 2, 1, full_uv, 6 },
        { "small", "tri.vert", "tri.frag", color, 0, 0, 0, 1, small, SPRITES * 3 },
    };
    for (size_t i = 0; i < sizeof scenes / sizeof scenes[0]; i++) bench_scene(&scenes[i]);
    bench_pushes();
}
