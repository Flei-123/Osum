#include <dlfcn.h>
#include <math.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/syscall.h>

#define FMT_F32 14
#define ACCESS_RW 3
#define RATE 48000
#define LATENCY_US 100000
#define PLAY_MS 1500
#define A_STREAMS 30
#define SI(slot, kind) (0x1000 + (slot) * 16 + (kind))
#define SI_PID 1
#define SI_PEAK 5
#define SI_FRAMES 6

static int bad;
static void check(const char *what, int ok)
{
    printf("ALSA %s %s\n", ok ? "ok" : "FAIL", what);
    if (!ok) bad++;
}

static long audget(long field) { return syscall(1850, field, 0, 0); }

#define SYMS(X) X(snd_config) X(snd_config_add) X(snd_config_copy) X(snd_config_delete) X(snd_config_get_id) \
    X(snd_config_get_string) X(snd_config_imake_integer) X(snd_config_search) X(snd_config_search_definition) \
    X(snd_lib_error_set_handler) X(snd_pcm_avail_update) X(snd_pcm_close) X(snd_pcm_delay) X(snd_pcm_drain) \
    X(snd_pcm_frames_to_bytes) X(snd_pcm_get_params) X(snd_pcm_hw_params_any) X(snd_pcm_hw_params_get_channels_max) \
    X(snd_pcm_hw_params_get_rate) X(snd_pcm_hw_params_set_rate_near) X(snd_pcm_hw_params_sizeof) X(snd_pcm_nonblock) \
    X(snd_pcm_open) X(snd_pcm_open_lconf) X(snd_pcm_pause) X(snd_pcm_poll_descriptors) X(snd_pcm_poll_descriptors_count) \
    X(snd_pcm_poll_descriptors_revents) X(snd_pcm_readi) X(snd_pcm_recover) X(snd_pcm_set_params) X(snd_pcm_start) \
    X(snd_pcm_state) X(snd_pcm_writei)

#define DECL(n) static void *p_##n;
SYMS(DECL)

static uint64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

typedef int (*open_fn)(void **, const char *, int, int);
typedef int (*params_fn)(void *, int, unsigned, unsigned, unsigned, int, unsigned);
typedef int (*getparams_fn)(void *, unsigned long *, unsigned long *);
typedef int (*count_fn)(void *);
typedef int (*pollfd_fn)(void *, struct pollfd *, unsigned);
typedef int (*revents_fn)(void *, struct pollfd *, unsigned, unsigned short *);
typedef long (*avail_fn)(void *);
typedef long (*write_fn)(void *, const void *, unsigned long);
typedef int (*delay_fn)(void *, long *);
typedef int (*state_fn)(void *);
typedef int (*close_fn)(void *);
typedef int (*drain_fn)(void *);
typedef int (*pause_fn)(void *, int);
typedef long (*bytes_fn)(void *, long);
typedef int (*any_fn)(void *, void *);
typedef unsigned long (*sizeof_fn)(void);
typedef int (*chmax_fn)(void *, unsigned *);
typedef int (*ratenear_fn)(void *, void *, unsigned *, int *);

int main(int argc, char **argv)
{
    const char *path = argc > 1 ? argv[1] : "./libasound.so.2";
    void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    check("dlopen", h != 0);
    if (!h) { printf("ALSA DONE bad=%d\n", bad + 1); return 1; }
    int missing = 0;
#define LOAD(n) if (!(p_##n = dlsym(h, #n))) { printf("ALSA FAIL dlsym %s\n", #n); missing++; }
    SYMS(LOAD)
    check("all 34 cubeb symbols resolve", missing == 0);
    if (missing) { printf("ALSA DONE bad=%d\n", bad + missing); return 1; }

    long streams_before = audget(A_STREAMS);
    void *pcm = 0;
    check("capture open is refused", ((open_fn)p_snd_pcm_open)(&pcm, "default", 1, 0) < 0);
    check("playback open", ((open_fn)p_snd_pcm_open)(&pcm, "default", 0, 0) == 0 && pcm);
    check("state after open is OPEN", ((state_fn)p_snd_pcm_state)(pcm) == 0);
    check("set_params float32 stereo 48000 100 ms",
          ((params_fn)p_snd_pcm_set_params)(pcm, FMT_F32, ACCESS_RW, 2, RATE, 1, LATENCY_US) == 0);
    check("state after set_params is PREPARED", ((state_fn)p_snd_pcm_state)(pcm) == 2);
    unsigned long buffer = 0, period = 0;
    check("get_params", ((getparams_fn)p_snd_pcm_get_params)(pcm, &buffer, &period) == 0);
    check("buffer is 4800 frames", buffer == 4800);
    check("period is a quarter buffer", period == 1200);
    check("frame is 8 bytes", ((bytes_fn)p_snd_pcm_frames_to_bytes)(pcm, 1) == 8);
    check("one poll descriptor", ((count_fn)p_snd_pcm_poll_descriptors_count)(pcm) == 1);
    struct pollfd pfd;
    memset(&pfd, 0, sizeof pfd);
    check("poll_descriptors", ((pollfd_fn)p_snd_pcm_poll_descriptors)(pcm, &pfd, 1) == 1 && pfd.fd >= 0);
    check("one kernel stream more than before", audget(A_STREAMS) == streams_before + 1);
    check("start", ((close_fn)p_snd_pcm_start)(pcm) == 0);

    float chunk[2 * 2400];
    unsigned long phase = 0;
    unsigned long total = 0;
    int wakeups = 0, wrote = 0, eagain = 0, peak_max = 0;
    uint64_t t0 = now_ms();
    uint64_t t_last = t0;
    uint64_t max_gap = 0;
    while (now_ms() - t0 < PLAY_MS) {
        int pr = poll(&pfd, 1, 200);
        if (pr <= 0) continue;
        uint64_t t_now = now_ms();
        if (t_now - t_last > max_gap) max_gap = t_now - t_last;
        t_last = t_now;
        wakeups++;
        unsigned short rev = 0;
        ((revents_fn)p_snd_pcm_poll_descriptors_revents)(pcm, &pfd, 1, &rev);
        long av = ((avail_fn)p_snd_pcm_avail_update)(pcm);
        if (av > (long)buffer) av = buffer;
        if (av <= 0) continue;
        if (av > 2400) av = 2400;
        for (long f = 0; f < av; f++) {
            float v = 0.5f * sinf(6.2831853f * 440.0f * (float)(phase++) / RATE);
            chunk[2 * f] = v;
            chunk[2 * f + 1] = v;
        }
        long w = ((write_fn)p_snd_pcm_writei)(pcm, chunk, av);
        if (w == -11) { eagain++; continue; }
        if (w > 0) { total += w; wrote++; }
        long pk = audget(SI(0, SI_PEAK));
        if (pk > peak_max) peak_max = pk;
    }
    long frames_k = audget(SI(0, SI_FRAMES));
    long delay = 0;
    ((delay_fn)p_snd_pcm_delay)(pcm, &delay);
    printf("ALSA stat wakeups=%d writes=%d eagain=%d total=%lu max_gap_ms=%lu peak=%d delay=%ld kernel_frames=%ld\n",
           wakeups, wrote, eagain, total, (unsigned long)max_gap, peak_max, delay, frames_k);
    check("wakeups paced by the timer (25 ms period): 30..100", wakeups >= 30 && wakeups <= 100);
    check("frames written follow the clock (1.5 s at 48 kHz: 60000..90000)", total >= 60000 && total <= 90000);
    check("kernel peak shows the sine (0.5 full scale: 14000..17000)", peak_max >= 14000 && peak_max <= 17000);
    check("delay never exceeds the buffer", delay >= 0 && (unsigned long)delay <= buffer);
    check("kernel slot belongs to this process", audget(SI(0, SI_PID)) == getpid());
    check("pause", ((pause_fn)p_snd_pcm_pause)(pcm, 1) == 0);

    unsigned long psz = ((sizeof_fn)p_snd_pcm_hw_params_sizeof)();
    check("hw_params sizeof is positive", psz > 0 && psz <= 256);
    char pbuf[256];
    check("hw_params_any", ((any_fn)p_snd_pcm_hw_params_any)(pcm, pbuf) == 0);
    unsigned chmax = 0;
    check("channels max is 2", ((chmax_fn)p_snd_pcm_hw_params_get_channels_max)(pbuf, &chmax) == 0 && chmax == 2);
    unsigned rate = 44100;
    int dir = 0;
    check("set_rate_near keeps 44100", ((ratenear_fn)p_snd_pcm_hw_params_set_rate_near)(pcm, pbuf, &rate, &dir) == 0 && rate == 44100);

    check("drain", ((drain_fn)p_snd_pcm_drain)(pcm) == 0);
    check("close", ((close_fn)p_snd_pcm_close)(pcm) == 0);
    usleep(1500000);
    check("kernel stream is gone after drain and close", audget(A_STREAMS) == streams_before);
    printf("ALSA DONE bad=%d\n", bad);
    return bad ? 1 : 0;
}
