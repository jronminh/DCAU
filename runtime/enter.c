// Android arm64 handoff for both provisioning and normal execution.
#include "dcau.h"
#include <err.h>
#include <stdlib.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/keyctl.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>

static int filter_syscalls(void)
{
    // Samsung KDP can hang in fsmount. Force the legacy mount API.
    // Android keeps the keys for /data in the session keyring. A login that
    // joins a new keyring (pam_keyinit) could no longer create files.
    struct sock_filter code[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_AARCH64, 0, 6),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_fsopen, 5, 0),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_fsmount, 4, 0),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_keyctl, 0, 2),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, KEYCTL_JOIN_SESSION_KEYRING, 2, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | ENOSYS),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EPERM),
    };
    struct sock_fprog program = { sizeof(code) / sizeof(code[0]), code };
    // Require CAP_SYS_ADMIN here. NoNewPrivs would break setuid sudo.
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program, 0UL, 0UL);
}

_Noreturn void enter(const char *root, char *const argv[])
{
    const char *term = getenv("TERM");
    char *saved = term ? strdup(term) : NULL;
    if (term && !saved)
        err(1, "save TERM");
    if (clearenv() || setenv("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", 1) ||
        (saved && setenv("TERM", saved, 1)))
        err(1, "prepare environment");
    free(saved);

    if (filter_syscalls() < 0)
        err(1, "seccomp");
    if (chroot(root) < 0 || chdir("/") < 0)
        err(1, "enter %s", root);
    // su -c can give the session leader a tty on stdin but no controlling tty.
    if (isatty(STDIN_FILENO)) {
        int tty = open("/dev/tty", O_RDONLY | O_NOCTTY);
        if (tty >= 0)
            close(tty);
        else if (ioctl(STDIN_FILENO, TIOCSCTTY, 1) < 0)
            warn("TIOCSCTTY");
    }
    execvp(argv[0], argv);
    err(1, "%s", argv[0]);
}
