// SPDX-License-Identifier: GPL-2.0-only
// Gate program: the Wayland test client as a real glibc app, on the session's socket and staying open.
#include <stdlib.h>

int demo_main(int argc, char **argv);

int main(void)
{
    char *socket = getenv("WAYLAND_DISPLAY");
    char *args[] = { "demo", socket ? socket : "", "1000000", 0 };
    return demo_main(3, args);
}
