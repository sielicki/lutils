// SPDX-License-Identifier: Apache-2.0
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "../ffi.hpp"
#ifdef __linux__
#include <linux/ioprio.h>
#include <sys/syscall.h>
#endif

extern "C" lean_obj_res lu_io_priority(uint32_t pid) noexcept {
#ifdef SYS_ioprio_get
    long value = ::syscall(SYS_ioprio_get, IOPRIO_WHO_PROCESS, static_cast<int>(pid));
    if (value < 0) return lutils::io_error();
    return lean_io_result_mk_ok(lean_box_uint32(static_cast<uint32_t>(value)));
#else
    return lutils::io_error(ENOTSUP);
#endif
}
