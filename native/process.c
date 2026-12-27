// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

#include <signal.h>
#include <sys/resource.h>

Result lu_kill(uint32_t pid, uint32_t sig) {
    if (!pid || pid > INT32_MAX) return failure("expected a positive PID");
    return kill((pid_t)pid, sig) ? sys_error() : done();
}

Result lu_priority(uint32_t pid, uint32_t shifted) {
    return setpriority(PRIO_PROCESS, pid, (int)shifted - 20) ? sys_error() : done();
}

Result lu_renice_get_priority(uint32_t pid) {
    errno = 0;
    int n = getpriority(PRIO_PROCESS, pid);
    return errno ? sys_error() : number(n);
}

Result lu_nice(void) {
    return lu_renice_get_priority(0);
}

static int detach_tty(void) {
    if (signal(SIGHUP, SIG_IGN) == SIG_ERR) return -1;
    if (isatty(STDIN_FILENO)) {
        int fd = open("/dev/null", O_RDONLY);
        if (fd < 0 || dup2(fd, STDIN_FILENO) < 0) return -1;
        close(fd);
    }
    if (isatty(STDOUT_FILENO)) {
        int fd = open("nohup.out", O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_NONBLOCK, 0600);
        if (fd < 0 || dup2(fd, STDOUT_FILENO) < 0) return -1;
        close(fd);
    }
    if (isatty(STDERR_FILENO) && dup2(STDOUT_FILENO, STDERR_FILENO) < 0) return -1;
    return 0;
}

static int foreground_group(void) {
    // The new group starts in the background. Block SIGTTOU only for the handoff.
    sigset_t block, old;
    if (sigemptyset(&block) || sigaddset(&block, SIGTTOU)) return -1;
    int fd = open("/dev/tty", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;  // No controlling terminal.
    int error = 0;
    if (sigprocmask(SIG_BLOCK, &block, &old)) {
        error = errno;
    } else {
        if (tcsetpgrp(fd, getpgrp())) error = errno;
        if (sigprocmask(SIG_SETMASK, &old, NULL)) error = errno;
    }
    close(fd);
    if (!error) return 0;
    errno = error;
    return -1;
}

// Replace this process so the caller sees the requested program's status and signals.
Result lu_launch(Arg mode, Arg option, Arg args) {
    const char *op = lean_string_cstr(mode), *value = lean_string_cstr(option);
    size_t n = lean_array_size(args);
    if (n == 0) return failure("expected a command");
    char **argv = calloc(n + 1, sizeof(*argv));
    if (!argv) return sys_error();
    for (size_t i = 0; i < n; i++)
        argv[i] = (char *)lean_string_cstr(lean_array_get_core(args, i));
    if (!strcmp(op, "nice")) {
        unsigned shifted;
        if (!numeric_id(value, &shifted) || shifted > 39) {
            free(argv);
            return failure("bad priority adjustment");
        }
        errno = 0;
        if (nice((int)shifted - 20) == -1 && errno) goto error;
    } else if (!strcmp(op, "setsid")) {
        // A process group leader cannot become a session leader without forking.
        if (!strcmp(value, "fork") || getpgrp() == getpid()) {
            pid_t child = fork();
            if (child < 0) goto error;
            if (child > 0) {
                free(argv);
                return done();
            }
            // Never return to the threaded Lean runtime in the child.
            if (setsid() >= 0) execvp(argv[0], argv);
            static const char msg[] = "setsid: failed to start command in new session\n";
            ssize_t ignored = write(STDERR_FILENO, msg, sizeof msg - 1);
            (void)ignored;
            _exit(1);
        }
        if (setsid() < 0) goto error;
    } else if (!strcmp(op, "setpgid")) {
        if (setpgid(0, 0)) goto error;
        if (!strcmp(value, "foreground") && foreground_group()) goto error;
    } else if (!strcmp(op, "nohup")) {
        if (detach_tty()) goto error;
    } else if (!strcmp(op, "chroot")) {
        if (chroot(value)) goto error;
        // After changing root, never return to the runtime with a different filesystem.
        if (chdir("/")) {
            dprintf(STDERR_FILENO, "chroot: cannot chdir to root directory: %s\n", strerror(errno));
            _exit(125);
        }
        execvp(argv[0], argv);
        int err = errno;
        dprintf(STDERR_FILENO, "chroot: failed to run command '%s': %s\n", argv[0], strerror(err));
        _exit(err == ENOENT ? 127 : 126);
    } else {
        free(argv);
        return failure("unsupported launch mode");
    }
    execvp(argv[0], argv);
error:;
    Result result = sys_error();
    free(argv);
    return result;
}

#if defined(__linux__)
#include <sys/syscall.h>
#endif

// Bind the signal to a specific process before checking its name. A task
// exiting during the lookup cannot redirect the signal to a reused PID.
Result lu_signal_named(uint32_t pid, uint32_t sig, Arg name) {
#if defined(SYS_pidfd_open) && defined(SYS_pidfd_send_signal)
    if (pid <= 1 || pid > INT32_MAX) return failure("invalid PID");
    int pfd = syscall(SYS_pidfd_open, pid, 0);
    if (pfd < 0) return errno == ESRCH ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
    char path[64], comm[64];
    snprintf(path, sizeof path, "/proc/%u/comm", pid);
    int fd = open(path, O_RDONLY);
    ssize_t n = fd < 0 ? -1 : read(fd, comm, sizeof comm);
    if (fd >= 0) close(fd);
    const char *target = lean_string_cstr(name);
    int matched = n > 0 && comm[n-1] == '\n' && (size_t)n == strlen(target) + 1 &&
                  !memcmp(comm, target, n - 1);
    if (matched && syscall(SYS_pidfd_send_signal, pfd, sig, NULL, 0) < 0) {
        int cause = errno;
        close(pfd);
        if (cause == ESRCH) return lean_io_result_mk_ok(lean_box(0));
        return failure(strerror(cause));
    }
    close(pfd);
    return lean_io_result_mk_ok(lean_box(matched));
#else
    return failure("requires Linux pidfd support");
#endif
}
