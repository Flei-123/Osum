// SPDX-License-Identifier: GPL-2.0-only
// Plays a sine through SDL3's default playback device. libSDL3 is loaded at run time, so the host that builds this
// needs no SDL headers; the few declarations below are SDL's public ABI.
#include <dlfcn.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define SDL_INIT_AUDIO 0x10u
#define SDL_DEFAULT_PLAYBACK 0xFFFFFFFFu
#define SDL_AUDIO_S16LE 0x8010
#define RATE 48000
#define SECONDS 2.5
#define AMPLITUDE 8000

struct spec {
    int format;
    int channels;
    int freq;
};

int main(int argc, char **argv)
{
    int hz = argc > 1 ? atoi(argv[1]) : 550;
    setvbuf(stdout, NULL, _IOLBF, 0); // a hung run is killed: its progress lines must already be out
    void *sdl = dlopen("libSDL3.so.0", RTLD_NOW);
    if (!sdl) {
        printf("sdlplay: %s\n", dlerror());
        return 1;
    }
    bool (*init)(uint32_t) = (bool (*)(uint32_t))dlsym(sdl, "SDL_Init");
    const char *(*error)(void) = (const char *(*)(void))dlsym(sdl, "SDL_GetError");
    const char *(*driver)(void) = (const char *(*)(void))dlsym(sdl, "SDL_GetCurrentAudioDriver");
    void *(*open_stream)(uint32_t, const struct spec *, void *, void *) =
        (void *(*)(uint32_t, const struct spec *, void *, void *))dlsym(sdl, "SDL_OpenAudioDeviceStream");
    bool (*put)(void *, const void *, int) = (bool (*)(void *, const void *, int))dlsym(sdl, "SDL_PutAudioStreamData");
    bool (*resume)(void *) = (bool (*)(void *))dlsym(sdl, "SDL_ResumeAudioStreamDevice");
    int (*queued)(void *) = (int (*)(void *))dlsym(sdl, "SDL_GetAudioStreamQueued");
    void (*delay)(uint32_t) = (void (*)(uint32_t))dlsym(sdl, "SDL_Delay");
    void (*quit)(void) = (void (*)(void))dlsym(sdl, "SDL_Quit");
    if (!init(SDL_INIT_AUDIO)) {
        printf("sdlplay: init: %s\n", error());
        return 1;
    }
    struct spec spec = { SDL_AUDIO_S16LE, 2, RATE };
    void *stream = open_stream(SDL_DEFAULT_PLAYBACK, &spec, 0, 0);
    if (!stream) {
        printf("sdlplay: open: %s\n", error());
        return 1;
    }
    printf("sdlplay: driver=%s\n", driver());
    int frames = (int)(RATE * SECONDS);
    int16_t *tone = malloc((size_t)frames * 4);
    for (int i = 0; i < frames; i++)
        tone[2 * i] = tone[2 * i + 1] = (int16_t)(sin(2 * M_PI * hz * i / RATE) * AMPLITUDE);
    if (!put(stream, tone, frames * 4) || !resume(stream)) {
        printf("sdlplay: play: %s\n", error());
        return 1;
    }
    for (int waited = 0; queued(stream) > 0 && waited < 200; waited++)
        delay(100);
    delay(300);
    printf("sdlplay: done queued=%d\n", queued(stream));
    quit();
    printf("sdlplay: quit\n");
    return 0;
}
