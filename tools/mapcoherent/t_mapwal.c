// SPDX-License-Identifier: GPL-2.0-only
// SQLite in WAL mode with mmap: two processes write at once (the -shm file and the database are MAP_SHARED),
// then the database must pass integrity_check and hold every row, also after a reboot.
//   t_mapwal [dir]          run
//   t_mapwal [dir] verify   check what reached the disk
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#include "sqlite3.h"

#define WRITERS 2
#define ROWS 400

static void check(const char *name, int ok) {
    printf("T mapwal.%s %s\n", name, ok ? "PASS" : "FAIL");
    fflush(stdout);
}

static int run_sql(sqlite3 *db, const char *sql) {
    char *why = 0;
    int rc = sqlite3_exec(db, sql, 0, 0, &why);
    if (rc != SQLITE_OK) printf("T debug mapwal rc=%d %s\n", rc, why ? why : "");
    sqlite3_free(why);
    return rc == SQLITE_OK;
}

static sqlite3 *open_db(const char *path) {
    sqlite3 *db = 0;
    if (sqlite3_open(path, &db) != SQLITE_OK) return 0;
    sqlite3_busy_timeout(db, 60000);
    return run_sql(db, "PRAGMA journal_mode=WAL; PRAGMA mmap_size=8388608; PRAGMA wal_autocheckpoint=20;") ? db : 0;
}

static int writer(const char *path, int w) {
    sqlite3 *db = open_db(path);
    if (!db) return 1;
    for (int i = 0; i < ROWS; i++) {
        char sql[160];
        snprintf(sql, sizeof sql, "INSERT INTO t VALUES(%d, %d, hex(randomblob(300)))", w, i);
        if (!run_sql(db, sql)) return 1;
    }
    return sqlite3_close(db) != SQLITE_OK;
}

static void one_value(sqlite3 *db, const char *sql, char *out, size_t cap) {
    sqlite3_stmt *st = 0;
    out[0] = 0;
    if (sqlite3_prepare_v2(db, sql, -1, &st, 0) == SQLITE_OK && sqlite3_step(st) == SQLITE_ROW)
        snprintf(out, cap, "%s", sqlite3_column_text(st, 0));
    sqlite3_finalize(st);
}

static void inspect(const char *path, const char *tag) {
    char got[64], name[48];
    sqlite3 *db = open_db(path);
    if (!db) { check("open", 0); return; }
    one_value(db, "PRAGMA integrity_check", got, sizeof got);
    snprintf(name, sizeof name, "%sintegrity", tag);
    check(name, !strcmp(got, "ok"));
    one_value(db, "SELECT count(*) FROM (SELECT DISTINCT w, i FROM t)", got, sizeof got);
    snprintf(name, sizeof name, "%sall_rows", tag);
    check(name, !strcmp(got, "800"));
    sqlite3_close(db);
}

int main(int argc, char **argv) {
    char path[256];
    snprintf(path, sizeof path, "%s/wal.db", argc > 1 ? argv[1] : "/w");
    if (argc > 2) {
        inspect(path, "reboot_");
        return 0;
    }
    unlink(path);
    sqlite3 *db = open_db(path);
    check("setup", db && run_sql(db, "CREATE TABLE t(w INT, i INT, body TEXT)"));
    sqlite3_close(db);
    for (int w = 0; w < WRITERS; w++)
        if (fork() == 0) _exit(writer(path, w));
    int good = 1, st = 0;
    while (wait(&st) > 0) good &= WIFEXITED(st) && WEXITSTATUS(st) == 0;
    check("writers", good);
    inspect(path, "");
    return 0;
}
