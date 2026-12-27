// SPDX-License-Identifier: Apache-2.0
#pragma once

#include "fd.hpp"
#include <lean/lean.h>
#include <cstring>
#include <cstdlib>
#include <memory>

namespace lutils {

inline lean_obj_res io_error(int code = errno) noexcept {
    auto message = lean_mk_string(std::strerror(code));
    return lean_io_result_mk_error(lean_mk_io_user_error(message));
}

inline lean_obj_res io_done(Result<void> status = {}) noexcept {
    if (!status) return io_error(status.error().code);
    return lean_io_result_mk_ok(lean_box(0));
}

// Prepare argv before making process-local changes. Replacing the applet
// directly preserves the command's PID, signal handling and exit status.
template<class Configure>
inline lean_obj_res exec_command(b_lean_obj_arg args, Configure configure) noexcept {
    const auto n = lean_array_size(args);
    if (n == 0) return io_error(EINVAL);
    std::unique_ptr<char*[], decltype(&std::free)> argv(
        static_cast<char**>(std::calloc(n + 1, sizeof(char*))), &std::free);
    if (!argv) return io_error(ENOMEM);
    for (std::size_t i = 0; i < n; ++i) {
        auto arg = lean_array_get_core(args, i);
        // execvp borrows the strings until the process image is replaced.
        argv[i] = const_cast<char*>(lean_string_cstr(arg));
    }
    auto status = configure();
    if (!status) return io_error(status.error().code);
    ::execvp(argv[0], argv.get());
    return io_error();
}

} // namespace lutils
