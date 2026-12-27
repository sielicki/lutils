// SPDX-License-Identifier: Apache-2.0
#include <lean/lean.h>
#include <sys/resource.h>
#include <cerrno>
#include <cstring>
#include <cstdint>

namespace {
uint64_t milliseconds(timeval t) noexcept {
    return static_cast<uint64_t>(t.tv_sec) * 1000 + t.tv_usec / 1000;
}
}

extern "C" lean_obj_res lu_child_cpu_ms() noexcept {
    rusage usage{};
    if (::getrusage(RUSAGE_CHILDREN, &usage) < 0) {
        auto message = lean_mk_string(std::strerror(errno));
        return lean_io_result_mk_error(lean_mk_io_user_error(message));
    }
    auto pair = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(pair, 0, lean_box_uint64(milliseconds(usage.ru_utime)));
    lean_ctor_set(pair, 1, lean_box_uint64(milliseconds(usage.ru_stime)));
    return lean_io_result_mk_ok(pair);
}
