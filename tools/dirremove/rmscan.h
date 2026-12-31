/* SPDX-License-Identifier: GPL-2.0-only
 * What `rm -rf` does to one directory: unlink every entry while reading it, in one pass. */
#ifndef RMSCAN_H
#define RMSCAN_H
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>

static int rmscan_fill(const char *dir, int count)
{
    char path[320];
    int made = 0;
    for (int i = 0; i < count; i++) {
        snprintf(path, sizeof path, "%s/file%04d", dir, i);
        int fd = open(path, O_CREAT | O_WRONLY, 0644);
        if (fd < 0)
            continue;
        made++;
        close(fd);
    }
    return made;
}

static int rmscan_pass(const char *dir)
{
    char path[320];
    struct dirent *entry;
    int removed = 0;
    DIR *d = opendir(dir);
    while (d && (entry = readdir(d))) {
        if (entry->d_name[0] == '.')
            continue;
        snprintf(path, sizeof path, "%s/%s", dir, entry->d_name);
        removed += unlink(path) == 0;
    }
    if (d)
        closedir(d);
    return removed;
}
#endif
