/* tools/vulkan/gl/pictures.h -- the last picture of each scene in a file, and the comparison of two drivers by those files. */
/* Samples at the edge of a very thin triangle get a color from far outside of it, where the last bit of a position already shows. So a few
 * bytes (STRAYS) may differ by more than ROUNDING, but by no more than STRAY. */
enum { PICTURE_FRAMES = 10, ROUNDING = 1, STRAYS = 12, STRAY = 8 };

static FILE *picture_file(const char *prefix, const char *scene, const char *mode)
{
    char path[300];
    snprintf(path, sizeof path, "%s.%s", prefix, scene);
    FILE *f = fopen(path, mode);
    if (!f) die(path);
    return f;
}

static void keep_picture(const char *prefix, const char *scene, const uint32_t *pixels)
{
    FILE *f = picture_file(prefix, scene, "wb");
    if (fwrite(pixels, 4, W * H, f) != W * H || fclose(f)) die("a picture cannot be written");
}

/* "GL same <scene> <largest difference of a color>, <how many differ by more than rounding> strays"; removes both files */
static int compare_pictures(const char *a, const char *b, const char *scene)
{
    FILE *f[2] = { picture_file(a, scene, "rb"), picture_file(b, scene, "rb") };
    long bytes = 0;
    int most = 0, strays = 0, x, y;
    while ((x = getc(f[0])) != EOF && (y = getc(f[1])) != EOF) {
        if (abs(x - y) > most) most = abs(x - y);
        strays += abs(x - y) > ROUNDING;
        bytes++;
    }
    for (int k = 0; k < 2; k++) {
        char path[300];
        fclose(f[k]);
        snprintf(path, sizeof path, "%s.%s", k ? b : a, scene);
        remove(path);
    }
    const int same = bytes == W * H * 4 && most <= STRAY && strays <= STRAYS;
    printf("GL %s %s %d, %d strays\n", same ? "same" : "different", scene, most, strays);
    return same;
}
