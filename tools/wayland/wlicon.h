/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/wlicon.h -- the drag icon of wlin.c (included by wlin.c, header-only on purpose: other gates build wlin.c alone).
 *
 * A browser hands start_drag a wl_surface with a picture of the dragged tab, and commits it AFTER start_drag (the surface has no
 * role before that, so wayd drops what it is given earlier). make_drag_icon() builds the surface, show_drag_icon() attaches and
 * commits it. This one is a 32x32 magenta square with an opaque
 * border-free fill, attached with the offset (-ICON_HOT, -ICON_HOT) like GTK does with the hotspot: the square covers the pointer
 * tip and extends up and to the left of it. input.sh takes a screenshot in the middle of the drag and looks for the magenta.
 */
#define ICON_SIZE 32
#define ICON_HOT 20
#define ICON_ARGB 0xFFFF00FFu

static struct wl_buffer *icon_buf;

static struct wl_surface *make_drag_icon(void)
{
    int stride = ICON_SIZE * 4, size = stride * ICON_SIZE, i;
    int fd = syscall(SYS_memfd_create, "wlin-icon", 0);
    uint32_t *px;
    struct wl_shm_pool *pool;
    struct wl_buffer *b;
    if (fd < 0 || ftruncate(fd, size) < 0)
        return NULL;
    px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED)
        return NULL;
    for (i = 0; i < ICON_SIZE * ICON_SIZE; i++)
        px[i] = ICON_ARGB;
    pool = wl_shm_create_pool(shm, fd, size);
    b = wl_shm_pool_create_buffer(pool, 0, ICON_SIZE, ICON_SIZE, stride, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    icon_buf = b;
    return wl_compositor_create_surface(comp);
}

static void show_drag_icon(struct wl_surface *s)
{
    wl_surface_attach(s, icon_buf, -ICON_HOT, -ICON_HOT);
    wl_surface_damage(s, 0, 0, ICON_SIZE, ICON_SIZE);
    wl_surface_commit(s);
}
