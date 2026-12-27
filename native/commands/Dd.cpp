// SPDX-License-Identifier: Apache-2.0
// Expose Cygwin's POSIX open flags and ftruncate in strict C++ modes.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../ffi.hpp"
#include <fcntl.h>

// Transfer ownership to Descriptor.withFd. Opening an existing file must
// never truncate or append before Lean checks the open descriptor.
extern "C" lean_obj_res lu_dd_open(b_lean_obj_arg path, uint8_t create) noexcept {
    int flags = O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC;
    if (create) flags |= O_CREAT | O_EXCL;
    int fd = ::open(lean_string_cstr(path), flags, 0666);
    if (fd < 0) return lutils::io_error();
    return lean_io_result_mk_ok(lean_box_uint32(fd));
}

// A named output starts at zero. Redirected stdout retains its initial position.
extern "C" lean_obj_res lu_dd_position(uint32_t fd, uint64_t bytes, uint8_t trim) noexcept {
    auto offset = static_cast<off_t>(bytes);
    if (offset < 0 || static_cast<uint64_t>(offset) != bytes) return lutils::io_error(EOVERFLOW);
    if (offset && ::lseek(fd, offset, SEEK_CUR) < 0) return lutils::io_error();
    if (trim && ::ftruncate(fd, offset)) return lutils::io_error();
    return lutils::io_done();
}

// Buffered stdio hides short reads from pipes. Each read is a distinct
// input record unless Lean requests more bytes for iflag=fullblock.
extern "C" lean_obj_res lu_dd_read(uint32_t fd, uint32_t size) noexcept {
    auto bytes = lean_alloc_sarray(1, 0, size);
    ssize_t n;
    do {
        n = ::read(fd, lean_sarray_cptr(bytes), size);
    } while (n < 0 && errno == EINTR);
    if (n < 0) {
        int error = errno;
        lean_dec(bytes);
        return lutils::io_error(error);
    }
    lean_sarray_set_size(bytes, static_cast<size_t>(n));
    return lean_io_result_mk_ok(bytes);
}
