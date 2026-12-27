// SPDX-License-Identifier: Apache-2.0
// Cygwin hides the descriptor-relative POSIX APIs in strict C++ modes.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "tar_extract.hpp"
#include <lean/lean.h>

extern "C" lean_obj_res lu_tar_member(b_lean_obj_arg name, b_lean_obj_arg target,
                                      b_lean_obj_arg contents, std::uint32_t mode,
                                      std::uint64_t stamp, std::uint8_t kind) noexcept {
    using namespace lutils::tar;
    auto result = extract(static_cast<Operation>(kind), lean_string_cstr(name),
                          lean_string_cstr(target),
                          {lean_sarray_cptr(contents), lean_sarray_size(contents)},
                          FileMode{mode}, Modified{stamp});
    if (!result) {
        auto message = lean_mk_string(std::strerror(result.error().code));
        return lean_io_result_mk_error(lean_mk_io_user_error(message));
    }
    return lean_io_result_mk_ok(lean_box(*result));
}
