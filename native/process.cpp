// SPDX-License-Identifier: Apache-2.0
#include "posix.hpp"
#include "ffi.hpp"

#include <signal.h>
#include <sys/resource.h>
#ifdef __linux__
#include <sys/syscall.h>
#endif

extern "C" Result lu_kill(uint32_t pid, uint32_t sig) noexcept {
    if (!pid || pid > INT32_MAX) return failure("expected a positive PID");
    return ::kill(static_cast<pid_t>(pid), sig) ? sys_error() : done();
}

extern "C" Result lu_priority(uint32_t pid, uint32_t shifted) noexcept {
    return ::setpriority(PRIO_PROCESS, pid, static_cast<int>(shifted) - 20) ? sys_error() : done();
}

extern "C" Result lu_get_priority(uint32_t pid) noexcept {
    errno = 0;
    int n = ::getpriority(PRIO_PROCESS, pid);
    return errno ? sys_error() : lean_io_result_mk_ok(lean_int64_to_int(n));
}

extern "C" Result lu_exec_nice(uint32_t shifted, Arg args) noexcept {
    return lutils::exec_command(args, [shifted]() -> lutils::Result<void> {
        errno = 0;
        if (::nice(static_cast<int>(shifted) - 20) == -1 && errno) return lutils::failure();
        return {};
    });
}

extern "C" Result lu_exec_nohup(Arg args) noexcept {
    return lutils::exec_command(args, []() -> lutils::Result<void> {
        if (::signal(SIGHUP, SIG_IGN) == SIG_ERR) return lutils::failure();
        if (::isatty(STDIN_FILENO)) {
            auto fd = lutils::OwnedFd::adopt(::open("/dev/null", O_RDONLY));
            if (!fd || ::dup2(fd->borrow().value, STDIN_FILENO) < 0) return lutils::failure();
        }
        if (::isatty(STDOUT_FILENO)) {
            constexpr int flags = O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_NONBLOCK;
            auto fd = lutils::OwnedFd::adopt(::open("nohup.out", flags, 0600));
            if (!fd || ::dup2(fd->borrow().value, STDOUT_FILENO) < 0) return lutils::failure();
        }
        if (::isatty(STDERR_FILENO) && ::dup2(STDOUT_FILENO, STDERR_FILENO) < 0)
            return lutils::failure();
        return {};
    });
}

extern "C" Result lu_exec_setpgid(uint8_t foreground, Arg args) noexcept {
    return lutils::exec_command(args, [foreground]() -> lutils::Result<void> {
        if (::setpgid(0, 0)) return lutils::failure();
        if (!foreground) return {};
        // Block SIGTTOU only while handing off the controlling terminal.
        sigset_t block, old;
        if (sigemptyset(&block) || sigaddset(&block, SIGTTOU)) return lutils::failure();
        auto tty = lutils::OwnedFd::adopt(::open("/dev/tty", O_RDONLY | O_CLOEXEC));
        if (!tty) return {};
        if (sigprocmask(SIG_BLOCK, &block, &old)) return lutils::failure();
        int error = ::tcsetpgrp(tty->borrow().value, ::getpgrp()) ? errno : 0;
        if (sigprocmask(SIG_SETMASK, &old, nullptr)) return lutils::failure();
        if (error) return lutils::failure(error);
        return {};
    });
}

extern "C" Result lu_exec_setsid(uint8_t force_fork, Arg args) noexcept {
    auto argv = lutils::borrow_strings(args);
    if (!argv) return sys_error();
    char **cmd = argv.get();
    // A process group leader cannot become a session leader without forking.
    if (force_fork || ::getpgrp() == ::getpid()) {
        pid_t child = ::fork();
        if (child < 0) return sys_error();
        if (child > 0) return done();
        // Never enter the threaded Lean runtime in the child.
        if (::setsid() >= 0) ::execvp(cmd[0], cmd);
        constexpr char msg[] = "setsid: failed to start command in new session\n";
        [[maybe_unused]] auto ignored = ::write(STDERR_FILENO, msg, sizeof msg - 1);
        ::_exit(1);
    }
    if (::setsid() >= 0) ::execvp(cmd[0], cmd);
    return sys_error();
}

extern "C" Result lu_exec_chroot(Arg dir, Arg args, uint32_t wrapper_failed,
                                 uint32_t cannot_invoke, uint32_t not_found) noexcept {
    auto argv = lutils::borrow_strings(args);
    if (!argv) return sys_error();
    char **cmd = argv.get();
    if (::chroot(lean_string_cstr(dir))) return sys_error();
    // Never return to the runtime after changing its filesystem root.
    if (::chdir("/")) {
        ::dprintf(STDERR_FILENO, "chroot: cannot chdir to root directory: %s\n", strerror(errno));
        ::_exit(static_cast<int>(wrapper_failed));
    }
    ::execvp(cmd[0], cmd);
    const int err = errno;
    ::dprintf(STDERR_FILENO, "chroot: failed to run command '%s': %s\n", cmd[0], strerror(err));
    ::_exit(static_cast<int>(err == ENOENT ? not_found : cannot_invoke));
}

extern "C" Result lu_pidfd_open(uint32_t pid) noexcept {
#if defined(SYS_pidfd_open) && defined(SYS_pidfd_send_signal)
    long fd = ::syscall(SYS_pidfd_open, pid, 0);
    if (fd < 0) return errno == ESRCH ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_box_uint32(static_cast<uint32_t>(fd)));
    return lean_io_result_mk_ok(some);
#else
    return failure("requires Linux pidfd support");
#endif
}

extern "C" Result lu_pidfd_send(uint32_t fd, uint32_t sig) noexcept {
#if defined(SYS_pidfd_send_signal)
    if (::syscall(SYS_pidfd_send_signal, fd, sig, nullptr, 0) == 0)
        return lean_io_result_mk_ok(lean_box(1));
    return errno == ESRCH ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
#else
    return failure("requires Linux pidfd support");
#endif
}
