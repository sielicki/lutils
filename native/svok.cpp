// SPDX-License-Identifier: Apache-2.0
#include "fd.hpp"
#include <lean/lean.h>
#include <cstring>
#include <fcntl.h>

// Opening the supervision FIFO for writing detects a reader without
// sending any commands. Never block on an abandoned FIFO.
extern "C" lean_obj_res lu_service_ok(b_lean_obj_arg path) noexcept {
    auto fd = lutils::OwnedFd::adopt(::open(lean_string_cstr(path), O_WRONLY | O_NONBLOCK));
    if (fd) return lean_io_result_mk_ok(lean_box_uint32(0));
    int error = fd.error().code;
    if (error == ENOENT || error == ENXIO) return lean_io_result_mk_ok(lean_box_uint32(100));
    auto message = lean_mk_string(std::strerror(error));
    return lean_io_result_mk_error(lean_mk_io_user_error(message));
}
