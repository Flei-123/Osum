#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/syscall.h>

#define SYS_AUDGET 1850
#define SLOTS 8
#define KIND_USED 0
#define KIND_PID 1
#define KIND_VOLUME 2
#define KIND_MUTED 3
#define KIND_RATE 4
#define KIND_PEAK 5
#define KIND_FRAMES 6
#define KIND_UNDERRUNS 7
#define POLL_US 200000
#define REPORT_MS 1000
#define ENOUGH_SECONDS 8
#define CMD_MAX 80

static long audget(long slot, long kind)
{
    return syscall(SYS_AUDGET, 0x1000 + slot * 16 + kind, 0, 0);
}

static unsigned long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (unsigned long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void read_cmd(long pid, char *out)
{
    char path[64];
    snprintf(path, sizeof path, "/proc/%ld/cmdline", pid);
    FILE *f = fopen(path, "r");
    size_t n = 0;
    if (f) {
        n = fread(out, 1, CMD_MAX - 1, f);
        fclose(f);
    }
    if (n == 0) {
        strcpy(out, "?");
        return;
    }
    out[n] = 0;
    for (size_t i = 0; i + 1 < n; i++)
        if (!out[i])
            out[i] = ' ';
}

int main(int argc, char **argv)
{
    int limit_s = argc > 1 ? atoi(argv[1]) : 120;
    unsigned long start = now_ms(), last_report = 0;
    long peak_max[SLOTS] = {0};
    long frames_first[SLOTS];
    int seen[SLOTS] = {0};
    int enough = 0;
    for (int s = 0; s < SLOTS; s++)
        frames_first[s] = -1;
    printf("MIX start limit=%d\n", limit_s);
    while (now_ms() - start < (unsigned long)limit_s * 1000 && !enough) {
        for (int s = 0; s < SLOTS; s++) {
            if (audget(s, KIND_USED) <= 0)
                continue;
            long peak = audget(s, KIND_PEAK);
            if (peak > peak_max[s])
                peak_max[s] = peak;
            long frames = audget(s, KIND_FRAMES);
            if (frames_first[s] < 0)
                frames_first[s] = frames;
            seen[s] = 1;
            if (peak_max[s] > 0 && frames - frames_first[s] >= 48000L * ENOUGH_SECONDS)
                enough = 1;
        }
        if (now_ms() - last_report >= REPORT_MS) {
            last_report = now_ms();
            for (int s = 0; s < SLOTS; s++) {
                if (audget(s, KIND_USED) <= 0)
                    continue;
                long pid = audget(s, KIND_PID);
                char cmd[CMD_MAX];
                read_cmd(pid, cmd);
                printf("MIX t=%lu slot=%d pid=%ld rate=%ld vol=%ld muted=%ld peakmax=%ld frames=%ld underruns=%ld cmd=%s\n",
                       (now_ms() - start) / 1000, s, pid, audget(s, KIND_RATE), audget(s, KIND_VOLUME),
                       audget(s, KIND_MUTED), peak_max[s], audget(s, KIND_FRAMES), audget(s, KIND_UNDERRUNS), cmd);
            }
            fflush(stdout);
        }
        usleep(POLL_US);
    }
    int count = 0;
    for (int s = 0; s < SLOTS; s++)
        count += seen[s];
    printf("MIX DONE streams=%d enough=%d\n", count, enough);
    return 0;
}
