/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/wlprot_primary.c -- primary selection part of the protocol test client.
 */
#include <errno.h>
#include <poll.h>
#include <stddef.h>
#include <string.h>
#include <unistd.h>

#include "primary-selection-unstable-v1-client-protocol.h"
#include "wlprot.h"

#define MIME "text/plain"
#define MARKED "marked by A"

static struct zwp_primary_selection_device_manager_v1 *primaries;
static struct zwp_primary_selection_device_v1 *device;
static struct zwp_primary_selection_offer_v1 *offer;
static int offer_ready, cancelled;

static void offer_type(void *d, struct zwp_primary_selection_offer_v1 *o, const char *mime) {}
static const struct zwp_primary_selection_offer_v1_listener offer_l = { offer_type };
static void device_offer(void *d, struct zwp_primary_selection_device_v1 *dev, struct zwp_primary_selection_offer_v1 *o)
{
    zwp_primary_selection_offer_v1_add_listener(o, &offer_l, NULL);
}
static void device_selection(void *d, struct zwp_primary_selection_device_v1 *dev, struct zwp_primary_selection_offer_v1 *o)
{
    offer = o;
    offer_ready = o != NULL;
}
static const struct zwp_primary_selection_device_v1_listener device_l = { device_offer, device_selection };

static void source_send(void *d, struct zwp_primary_selection_source_v1 *s, const char *mime, int32_t fd)
{
    if (write(fd, MARKED, strlen(MARKED)) < 0)
        say("primary write errno=%d", errno);
    close(fd);
}
static void source_cancelled(void *d, struct zwp_primary_selection_source_v1 *s) { cancelled = 1; }
static const struct zwp_primary_selection_source_v1_listener source_l = { source_send, source_cancelled };

static struct zwp_primary_selection_source_v1 *new_source(void)
{
    struct zwp_primary_selection_source_v1 *source = zwp_primary_selection_device_manager_v1_create_source(primaries);

    zwp_primary_selection_source_v1_add_listener(source, &source_l, NULL);
    zwp_primary_selection_source_v1_offer(source, MIME);
    return source;
}

void primary_start(struct zwp_primary_selection_device_manager_v1 *manager)
{
    primaries = manager;
    device = zwp_primary_selection_device_manager_v1_get_device(primaries, seat);
    zwp_primary_selection_device_v1_add_listener(device, &device_l, NULL);
}

int primary_wait_offer(int ms) { return pump(&offer_ready, ms); }

/* Receives the current offer; the owner (maybe this very client) answers while we pump. */
void primary_paste(const char *key)
{
    char text[64] = "";
    int ends[2], got = 0;
    long end = now_ms() + 5000;

    if (!offer || pipe(ends) != 0) {
        say("primary %s=(none)", key);
        return;
    }
    zwp_primary_selection_offer_v1_receive(offer, MIME, ends[1]);
    close(ends[1]);
    while (now_ms() < end) {
        struct pollfd p = { ends[0], POLLIN, 0 };

        pump(NULL, 50);
        if (poll(&p, 1, 0) > 0) {
            int n = read(ends[0], text + got, sizeof text - 1 - got);

            if (n <= 0)
                break;
            got += n;
        }
    }
    close(ends[0]);
    say("primary %s=%s", key, text);
}

void primary_steps(uint32_t key_serial)
{
    zwp_primary_selection_device_v1_set_selection(device, new_source(), key_serial + 100000);
    pump(&cancelled, 3000);
    say("primary bad-serial-cancelled=%d", cancelled);
    offer_ready = 0;
    zwp_primary_selection_device_v1_set_selection(device, new_source(), key_serial);
    primary_wait_offer(3000);
    primary_paste("self");
}
