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

// A null-terminated pointer vector for exec arguments or an explicit environment.
// The Lean array owns the strings and must stay alive through the syscall.
inline auto borrow_strings(b_lean_obj_arg args) noexcept {
    const auto n = lean_array_size(args);
    std::unique_ptr<char*[], decltype(&std::free)> strings(
        static_cast<char**>(std::calloc(n + 1, sizeof(char*))), &std::free);
    if (strings) {
        for (std::size_t i = 0; i < n; ++i)
            strings[i] = const_cast<char*>(lean_string_cstr(lean_array_get_core(args, i)));
    }
    return strings;
}

// Prepare argv before making process-local changes. Replacing the applet
// directly preserves the command's PID, signal handling and exit status.
template<class Configure>
inline lean_obj_res exec_command(b_lean_obj_arg args, Configure configure) noexcept {
    if (lean_array_size(args) == 0) return io_error(EINVAL);
    auto argv = borrow_strings(args);
    if (!argv) return io_error(ENOMEM);
    auto status = configure();
    if (!status) return io_error(status.error().code);
    ::execvp(argv[0], argv.get());
    return io_error();
}

} // namespace lutils
