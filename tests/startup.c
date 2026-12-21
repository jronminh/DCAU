// Time two already provisioned launchers on the device, including teardown.
// Run as root. Both launchers must use the same Debian tree.
#include <err.h>
#include <stdio.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static long long now_ns(void)
{
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t))
        err(1, "clock_gettime");
    return t.tv_sec * 1000000000LL + t.tv_nsec;
}

static double elapsed_ms(const char *launcher)
{
    long long start = now_ns();
    pid_t pid = fork();
    if (pid < 0)
        err(1, "fork");
    if (pid == 0) {
        execl(launcher, launcher, "/bin/true", (char *)NULL);
        err(1, "%s", launcher);
    }
    int status;
    if (waitpid(pid, &status, 0) < 0)
        err(1, "waitpid");
    if (!WIFEXITED(status) || WEXITSTATUS(status))
        errx(1, "%s failed with wait status %#x", launcher, status);
    return (now_ns() - start) / 1e6;
}

int main(int argc, char **argv)
{
    if (argc != 3)
        errx(2, "usage: startup BASELINE CANDIDATE");
    puts("pair,baseline_ms,candidate_ms");
    for (int i = -2; i < 20; ++i) {
        double ms[2];
        int first = i & 1;
        ms[first] = elapsed_ms(argv[1 + first]);
        ms[!first] = elapsed_ms(argv[1 + !first]);
        if (i >= 0)
            printf("%d,%.3f,%.3f\n", i + 1, ms[0], ms[1]);
    }
}
