// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

#include <sys/ioctl.h>
#ifdef __linux__
#include <linux/fs.h>
#include <sys/mount.h>

static Result blockdev_error(const char *operation, const char *name) {
    char *message;
    if (asprintf(&message, "%s %s: %s", operation, name, strerror(errno)) < 0)
        return sys_error();
    Result r = failure(message);
    free(message);
    return r;
}
#endif

Result lu_blockdev(Arg query, Arg dev) {
#ifdef __linux__
    const char *op = lean_string_cstr(query);
    const char *path = lean_string_cstr(dev);
    int fd = open(path, O_RDONLY | O_NONBLOCK);
    if (fd < 0) return blockdev_error("cannot open", path);
    Result r;
    if (!strcmp(op, "--getsz")) {
        unsigned long long size;
        struct stat st;
        // Only --getsz accepts a regular file as a disk image.
        if (ioctl(fd, BLKGETSIZE64, &size) == 0)
            r = number(size / 512);
        else if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode))
            r = number(st.st_size / 512);
        else
            r = failure("could not get device size");
    } else if (!strcmp(op, "--getsize64")) {
        unsigned long long size;
        r = ioctl(fd, BLKGETSIZE64, &size)
            ? blockdev_error("ioctl error on", "BLKGETSIZE64") : number(size);
    } else {
        int ro = !strcmp(op, "--getro");
        int n;
        r = ioctl(fd, ro ? BLKROGET : BLKSSZGET, &n)
            ? blockdev_error("ioctl error on", ro ? "BLKROGET" : "BLKSSZGET") : number(n);
    }
    close(fd);
    return r;
#else
    return failure("requires Linux block device ioctls");
#endif
}

Result lu_mount_op(Arg action, Arg target) {
#ifdef __linux__
    const char *op = lean_string_cstr(action), *path = lean_string_cstr(target);
    if (!strcmp(op, "umount")) return umount(path) ? sys_error() : done();
    int freeze = !strcmp(op, "freeze");
    if (!freeze && strcmp(op, "thaw")) return failure("unknown operation");
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    char *message;
    if (fd < 0) {
        if (asprintf(&message, "cannot open %s: %s", path, strerror(errno)) < 0)
            return sys_error();
    } else {
        int rc = ioctl(fd, freeze ? FIFREEZE : FITHAW, 0);
        int cause = errno;
        close(fd);
        if (!rc) return done();
        if (asprintf(&message, "%s: %s failed: %s", path,
                     freeze ? "freeze" : "unfreeze", strerror(cause)) < 0)
            return sys_error();
    }
    Result result = failure(message);
    free(message);
    return result;
#else
    return failure("requires Linux mount operations");
#endif
}

#include <termios.h>

Result lu_terminal(Arg request) {
    const char *op = lean_string_cstr(request);
    if (!strcmp(op, "mesg") || !strcmp(op, "y") || !strcmp(op, "n")) {
        // Return the state on success and an empty string if no stream is a tty.
        int fd = STDIN_FILENO;
        while (fd <= STDERR_FILENO && !isatty(fd)) fd++;
        if (fd > STDERR_FILENO) return text("");
        struct stat st;
        if (fstat(fd, &st)) return sys_error();
        if (!strcmp(op, "mesg")) return text((st.st_mode & (S_IWGRP | S_IWOTH)) ? "y" : "n");
        mode_t bits = st.st_mode & 0777;
        if (*op == 'y') bits |= S_IWGRP;
        else bits &= ~(S_IWGRP | S_IWOTH);
        return fchmod(fd, bits) ? sys_error() : text(op);
    }
    char buf[128];
    if (!strcmp(op, "size")) {
        struct winsize ws;
        if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws)) return sys_error();
        snprintf(buf, sizeof buf, "%u %u", ws.ws_row, ws.ws_col);
        return text(buf);
    }
    struct termios t;
    if (tcgetattr(STDIN_FILENO, &t)) return sys_error();
    if (!strcmp(op, "flags")) {
        snprintf(buf, sizeof buf, "%secho %sicanon %sisig %sixon %sopost",
            t.c_lflag & ECHO ? "" : "-", t.c_lflag & ICANON ? "" : "-",
            t.c_lflag & ISIG ? "" : "-", t.c_iflag & IXON ? "" : "-",
            t.c_oflag & OPOST ? "" : "-");
        return text(buf);
    }
    if (!strcmp(op, "reset")) {
        // Recover interactive line editing after a program leaves the tty raw.
        // Preserve baud rates, hardware settings and user-defined control keys.
        t.c_lflag |= ECHO | ECHOE | ECHOK | ICANON | IEXTEN | ISIG;
        t.c_lflag &= ~(ECHONL | NOFLSH | TOSTOP);
        t.c_iflag &= ~(IGNBRK | IGNCR | INLCR | ISTRIP | IXOFF | PARMRK);
        t.c_iflag |= BRKINT | ICRNL | IXON;
        t.c_oflag |= OPOST | ONLCR;
    } else if (!strcmp(op, "echo")) t.c_lflag |= ECHO;
    else if (!strcmp(op, "-echo")) t.c_lflag &= ~ECHO;
    else if (!strcmp(op, "icanon")) t.c_lflag |= ICANON;
    else if (!strcmp(op, "-icanon")) t.c_lflag &= ~ICANON;
    else return failure("invalid terminal operation");
    return tcsetattr(STDIN_FILENO, TCSANOW, &t) ? sys_error() : text("");
}
