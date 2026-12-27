// SPDX-License-Identifier: Apache-2.0
#pragma once

#include "fd.hpp"
#include <lean/lean.h>
#include <cstring>

namespace lutils {

inline lean_obj_res io_error(int code = errno) noexcept {
    auto message = lean_mk_string(std::strerror(code));
    return lean_io_result_mk_error(lean_mk_io_user_error(message));
}

inline lean_obj_res io_done(Result<void> status = {}) noexcept {
    if (!status) return io_error(status.error().code);
    return lean_io_result_mk_ok(lean_box(0));
}

} // namespace lutils
