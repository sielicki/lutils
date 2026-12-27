// SPDX-License-Identifier: Apache-2.0
#include <lean/lean.h>
#include <cerrno>
#include <cstring>
#include <sys/stat.h>

// Match Tar.Attributes' four boxed Nat fields, in declaration order.
// USTAR creation has always clamped pre-epoch mtimes to zero.
extern "C" lean_obj_res lu_tar_attributes(b_lean_obj_arg name) noexcept {
    struct stat st {};
    if (lstat(lean_string_cstr(name), &st)) {
        auto message = lean_mk_string(std::strerror(errno));
        return lean_io_result_mk_error(lean_mk_io_user_error(message));
    }
    auto fields = lean_alloc_ctor(0, 4, 0);
    lean_ctor_set(fields, 0, lean_uint64_to_nat(st.st_mode & 07777));
    lean_ctor_set(fields, 1, lean_uint64_to_nat(st.st_uid));
    lean_ctor_set(fields, 2, lean_uint64_to_nat(st.st_gid));
    lean_ctor_set(fields, 3, lean_uint64_to_nat(st.st_mtime < 0 ? 0 : st.st_mtime));
    return lean_io_result_mk_ok(fields);
}
