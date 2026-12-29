/* shell: /bin/sh takes the calls Linux programs make (glibc's system() and popen() use `sh -c -- command`). */
#define TNAME "shell"
#include "t.h"
#include <stdlib.h>
#include <sys/wait.h>

/* runs /bin/sh with the given arguments and returns its exit status, -1 if it did not exit */
static int sh_status(char *const argv[])
{
    int st = 0;
    pid_t p = fork();
    if (p == 0) {
        execv("/bin/sh", argv);
        _exit(126);
    }
    return p > 0 && waitpid(p, &st, 0) == p && WIFEXITED(st) ? WEXITSTATUS(st) : -1;
}

int main(void)
{
    char *plain[] = { "sh", "-c", "exit 7", 0 };
    char *ended[] = { "sh", "-c", "--", "exit 7", 0 };
    int rc = sh_status(plain);
    CHECK("dash_c", rc == 7, "status %d", rc);
    rc = sh_status(ended);
    CHECK("dash_c_end_of_options", rc == 7, "status %d", rc);
    return 0;
}
