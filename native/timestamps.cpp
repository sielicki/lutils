// SPDX-License-Identifier: Apache-2.0
#include "posix.hpp"

// Lean passes Int64 values as their uint64_t bit patterns.
extern "C" Result lu_touch(Arg path, uint64_t atime, uint32_t ansec, uint64_t mtime,
                           uint32_t mnsec, uint8_t use_now, uint8_t no_create,
                           uint8_t access, uint8_t modify, uint8_t no_follow) noexcept {
    const char *name = lean_string_cstr(path);
    timespec selected[2] = {{0, UTIME_NOW}, {0, UTIME_NOW}};
    if (!use_now) {
        selected[0] = {static_cast<time_t>(static_cast<int64_t>(atime)), static_cast<long>(ansec)};
        selected[1] = {static_cast<time_t>(static_cast<int64_t>(mtime)), static_cast<long>(mnsec)};
        if (static_cast<uint64_t>(selected[0].tv_sec) != atime ||
            static_cast<uint64_t>(selected[1].tv_sec) != mtime ||
            ansec >= 1000000000 || mnsec >= 1000000000)
            return failure("timestamp out of range");
    }
    if (!access) selected[0].tv_nsec = UTIME_OMIT;
    if (!modify) selected[1].tv_nsec = UTIME_OMIT;
    const timespec *times = access && modify && use_now ? nullptr : selected;
    const int flags = no_follow ? AT_SYMLINK_NOFOLLOW : 0;
    if (utimensat(AT_FDCWD, name, times, flags) == 0) return done();
    if (errno != ENOENT) return sys_error();
    if (no_create) return done();
    if (no_follow) return sys_error();  // Never open a missing path under -h.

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

extern "C" Result lu_mtime(Arg path) noexcept {
    struct stat st {};
    if (stat(lean_string_cstr(path), &st)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint64(static_cast<uint64_t>(st.st_mtime)));
}

extern "C" Result lu_local_time(uint64_t raw) noexcept {
    const auto seconds = static_cast<time_t>(static_cast<int64_t>(raw));
    if (static_cast<uint64_t>(seconds) != raw) return failure("timestamp out of range");
    struct tm t {};
    if (!localtime_r(&seconds, &t)) return sys_error();

    // Match LocalTime's boxed fields. Lean converts the year and month origins.
    auto fields = lean_alloc_ctor(0, 6, 0);
    lean_ctor_set(fields, 0, lean_int64_to_int(t.tm_year));
    lean_ctor_set(fields, 1, lean_uint64_to_nat(t.tm_mon));
    lean_ctor_set(fields, 2, lean_uint64_to_nat(t.tm_mday));
    lean_ctor_set(fields, 3, lean_uint64_to_nat(t.tm_hour));
    lean_ctor_set(fields, 4, lean_uint64_to_nat(t.tm_min));
    lean_ctor_set(fields, 5, lean_uint64_to_nat(t.tm_sec));
    return lean_io_result_mk_ok(fields);
}
