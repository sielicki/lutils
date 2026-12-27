// SPDX-License-Identifier: Apache-2.0
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../ffi.hpp"
#include <fcntl.h>
#include <sys/stat.h>

extern "C" lean_obj_res lu_readahead(b_lean_obj_arg path) noexcept {
    using namespace lutils;
#ifdef __linux__
    auto file = OwnedFd::adopt(::open(lean_string_cstr(path), O_RDONLY | O_NONBLOCK | O_CLOEXEC));
    if (!file) return io_error(file.error().code);
    auto fd = file->borrow();
    struct stat info {};
    if (::fstat(fd.value, &info)) return io_error();
    if (!S_ISREG(info.st_mode)) return io_error(EINVAL);
    if (::readahead(fd.value, 0, static_cast<size_t>(info.st_size)) < 0) return io_error();
    return io_done(file->close());
#else
    return io_error(ENOTSUP);
#endif
}
