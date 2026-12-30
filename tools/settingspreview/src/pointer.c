// SPDX-License-Identifier: GPL-2.0-only
// Scripted pointer: OSUMRUN_POINTER="<x>,<y>,<buttons> <x>,<y>,<buttons> ..." in window pixels, one step per
// OSUMRUN_POINTER_MS (default 40). Positions outside the window (also negative) are what the real window server sends
// to the window that holds a pressed pointer (kernel/ui/wm/wmcapture.fi).
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "pointer.h"

enum { E_DOWN = 2, E_UP = 3, E_MOVE = 4 }; // kernel/ui/wm/wmlayout.fi
#define DEFAULT_STEP_MS 40

static const char *script;
static uint64_t step_ms = DEFAULT_STEP_MS, last_step_ms;
static int buttons;

void pointer_init(void) {
    const char *step = getenv("OSUMRUN_POINTER_MS");
    script = getenv("OSUMRUN_POINTER");
    if (script) script += strspn(script, " ");
    if (step && *step) step_ms = strtoull(step, NULL, 10);
}

int pointer_pending(void) {
    return script && *script;
}

int pointer_next(uint64_t now_ms, uint64_t event[2]) {
    if (!pointer_pending() || now_ms - last_step_ms < step_ms) return 0;
    int x, y, held, length;
    if (sscanf(script, "%d,%d,%d%n", &x, &y, &held, &length) != 3) {
        fprintf(stderr, "osumrun: bad pointer step '%s'\n", script);
        exit(2);
    }
    script += length;
    script += strspn(script, " ");
    last_step_ms = now_ms;
    event[0] = held == buttons ? E_MOVE : held ? E_DOWN : E_UP;
    event[1] = (uint64_t)(x & 0xFFFF) << 32 | (uint64_t)(y & 0xFFFF) << 16 | (uint64_t)((held ? held : buttons) & 0xFFFF);
    buttons = held;
    return 1;
}
