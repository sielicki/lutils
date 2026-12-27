// SPDX-License-Identifier: Apache-2.0
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../ffi.hpp"
#include <fcntl.h>
#include <sys/stat.h>

extern "C" lean_obj_res lu_fallocate(
    b_lean_obj_arg path, uint64_t offset, uint64_t length) noexcept {
    using namespace lutils;
#ifdef __linux__
    static_assert(sizeof(off_t) >= sizeof(int64_t));
    auto file = OwnedFd::adopt(::open(lean_string_cstr(path),
        O_RDWR | O_CREAT | O_NOCTTY | O_NONBLOCK | O_CLOEXEC, 0666));
    if (!file) return io_error(file.error().code);
    auto fd = file->borrow();
    struct stat info {};
    if (::fstat(fd.value, &info)) return io_error();
    if (!S_ISREG(info.st_mode)) return io_error(EINVAL);
    // POSIX returns the error code directly instead of setting errno.
    int code = ::posix_fallocate(fd.value, static_cast<off_t>(offset), static_cast<off_t>(length));
    if (code) return io_error(code);
    return io_done(file->close());
#else
    return io_error(ENOTSUP);
#endif
}
