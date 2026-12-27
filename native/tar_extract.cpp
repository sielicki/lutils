// SPDX-License-Identifier: Apache-2.0
// Cygwin hides the descriptor-relative POSIX APIs in strict C++ modes.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "tar_extract.hpp"
#include <lean/lean.h>
#include <cstring>

namespace {
std::string_view text(b_lean_obj_arg value) noexcept {
    return {lean_string_cstr(value), lean_string_size(value) - 1};
}

struct Components {
    b_lean_obj_arg parts;
    std::size_t size() const noexcept { return lean_array_size(parts); }
    std::string_view operator[](std::size_t i) const noexcept {
        return text(lean_array_get_core(parts, i));
    }
};
} // namespace

extern "C" lean_obj_res lu_tar_member(b_lean_obj_arg name, b_lean_obj_arg source,
                                      b_lean_obj_arg target, b_lean_obj_arg contents,
                                      std::uint32_t mode, std::uint64_t stamp,
                                      std::uint8_t restore, std::uint8_t kind) noexcept {
    using namespace lutils::tar;
    auto result = extract(static_cast<Operation>(kind), Components{name}, Components{source},
                          text(target), {lean_sarray_cptr(contents), lean_sarray_size(contents)},
                          FileMode{mode}, Modified{stamp, restore != 0});
    if (!result) {
        auto message = lean_mk_string(std::strerror(result.error().code));
        return lean_io_result_mk_error(lean_mk_io_user_error(message));
    }
    return lean_io_result_mk_ok(lean_box(*result));
}
