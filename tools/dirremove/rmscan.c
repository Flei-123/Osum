/* SPDX-License-Identifier: GPL-2.0-only
 * rmscan <dir> <count>: fills dir, removes everything in one reading pass, reports what a second pass still finds. */
#include "rmscan.h"
#include <stdlib.h>

int main(int argc, char **argv)
{
    if (argc != 3)
        return 2;
    int made = rmscan_fill(argv[1], atoi(argv[2]));
    int removed = rmscan_pass(argv[1]);
    printf("RMSCAN %s made=%d removed=%d left=%d\n", argv[1], made, removed, rmscan_pass(argv[1]));
    return 0;
}
