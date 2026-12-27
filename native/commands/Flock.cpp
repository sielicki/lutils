// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#include <sys/file.h>

extern "C" lean_obj_res lu_flock_fd(
    uint32_t raw, uint8_t shared, uint8_t unlock, uint8_t nonblock) noexcept {
    using namespace lutils;
    BorrowedFd fd{static_cast<int>(raw)};
    int mode = unlock ? LOCK_UN : (shared ? LOCK_SH : LOCK_EX);
    if (nonblock) mode |= LOCK_NB;
    while (::flock(fd.value, mode) < 0) {
        if (errno == EINTR) continue;
        if (nonblock && errno == EWOULDBLOCK) return lean_io_result_mk_ok(lean_box(0));
        return io_error();
    }
    return lean_io_result_mk_ok(lean_box(1));
}
