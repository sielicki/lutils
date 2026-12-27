// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#include <sys/resource.h>

namespace {
// Only lower the inherited soft value. Never relax a stricter limit or
// change the hard ceiling. A missing option leaves the resource untouched.
template<class Resource>
lutils::Result<void> cap(Resource resource, b_lean_obj_arg value) noexcept {
    if (lean_is_scalar(value)) return {};
    const rlim_t requested = lean_unbox_uint32(lean_ctor_get(value, 0));
    rlimit limits{};
    if (::getrlimit(resource, &limits) < 0) return lutils::failure();
    if (limits.rlim_cur != RLIM_INFINITY && limits.rlim_cur <= requested) return {};
    limits.rlim_cur = requested;
    if (::setrlimit(resource, &limits) < 0) return lutils::failure();
    return {};
}
}

extern "C" lean_obj_res lu_softlimit_exec(
    b_lean_obj_arg args, b_lean_obj_arg core, b_lean_obj_arg file_size,
    b_lean_obj_arg open_files, b_lean_obj_arg cpu) noexcept {
    return lutils::exec_command(args, [=]() -> lutils::Result<void> {
        if (auto r = cap(RLIMIT_CORE, core); !r) return r;
        if (auto r = cap(RLIMIT_FSIZE, file_size); !r) return r;
        if (auto r = cap(RLIMIT_NOFILE, open_files); !r) return r;
        return cap(RLIMIT_CPU, cpu);
    });
}
