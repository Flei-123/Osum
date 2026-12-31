// SPDX-License-Identifier: GPL-2.0-only
// tools/vulkan/bench_pushes.h -- scene of bench.h: many small draws with pushed uniforms (boxes.h). Nearly all of its time is the driver itself.

enum { PUSHES_COLUMNS = 50, PUSHES_ROWS = 40 };

static void pushes_frame(Boxes *s, Target *t)
{
    begin();
    begin_pass(t, 0, 0, 0, 1);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, s->pipe);
    set_vp(0, 0, W, H, 0, 0, W, H);
    for (int i = 0; i < PUSHES_COLUMNS * PUSHES_ROWS; i++) {
        push_box(s, i);
        vkCmdDraw(cb, 4, 1, 0, 0);
    }
    vkCmdEndRendering(cb);
}

static void bench_pushes(void)
{
    Target t = mktarget(VK_FORMAT_B8G8R8A8_UNORM, 0);
    Boxes s = boxes_new(t.fmt, PUSHES_COLUMNS, PUSHES_ROWS, .03f, .04f);
    double ms[FRAMES];
    for (int f = -2; f < FRAMES; f++) {
        const double t0 = now_ms();
        pushes_frame(&s, &t);
        if (!submit_wait()) { printf("VK lost pushes\n"); return; }
        if (f >= 0) ms[f] = now_ms() - t0;
    }
    report("pushes", ms);
}
