// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

// Lean passes Int64 values as their uint64_t bit patterns.
Result lu_touch(Arg path, uint64_t atime, uint32_t ansec, uint64_t mtime, uint32_t mnsec,
                uint8_t use_now, uint8_t no_create, uint8_t access, uint8_t modify) {
    const char *name = lean_string_cstr(path);
    struct timespec selected[2] = {{0, UTIME_NOW}, {0, UTIME_NOW}};
    if (!use_now) {
        selected[0] = (struct timespec){(time_t)(int64_t)atime, ansec};
        selected[1] = (struct timespec){(time_t)(int64_t)mtime, mnsec};
        if ((int64_t)selected[0].tv_sec != (int64_t)atime ||
            (int64_t)selected[1].tv_sec != (int64_t)mtime ||
            ansec >= 1000000000 || mnsec >= 1000000000)
            return failure("timestamp out of range");
    }
    if (access != modify) selected[access ? 1 : 0].tv_nsec = UTIME_OMIT;
    const struct timespec *times = access == modify && use_now ? NULL : selected;
    if (utimensat(AT_FDCWD, name, times, 0) == 0) return done();
    if (errno != ENOENT) return sys_error();
    if (no_create) return done();

    // Follow dangling symlinks without truncating a file created concurrently.
    int fd = open(name, O_WRONLY | O_CREAT | O_NONBLOCK | O_NOCTTY | O_CLOEXEC, 0666);
    if (fd < 0) return sys_error();
    if (futimens(fd, times)) {
        Result error = sys_error();
        close(fd);
        return error;
    }
    return close(fd) ? sys_error() : done();
}

Result lu_pr_timestamp(Arg path) {
    const char *name = lean_string_cstr(path);
    time_t seconds;
    if (!strcmp(name, "-")) {
        seconds = time(NULL);
        if (seconds == (time_t)-1) return sys_error();
    } else {
        struct stat st;
        if (stat(name, &st)) return sys_error();
        seconds = st.st_mtime;
    }
    struct tm local;
    char stamp[64];
    if (!localtime_r(&seconds, &local)) return sys_error();
    if (!strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M", &local))
        return failure("cannot format page timestamp");
    return text(stamp);
}
