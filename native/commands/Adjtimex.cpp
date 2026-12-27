// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <array>
#include <sys/timex.h>
#endif

extern "C" lean_obj_res lu_query_timex() noexcept {
#ifdef __linux__
    // Zero modes is the read-only query. No caller can request an adjustment.
    struct timex tx {};
    int state = ::adjtimex(&tx);
    if (state < 0) return lutils::io_error();

    std::array<int64_t, 12> fields{
        tx.offset, tx.freq, tx.maxerror, tx.esterror, tx.status, tx.constant,
        tx.precision, tx.tolerance, tx.tick, tx.time.tv_sec, tx.time.tv_usec, state
    };
    auto values = lean_alloc_array(0, fields.size());
    for (auto field : fields) values = lean_array_push(values, lean_int64_to_int(field));
    return lean_io_result_mk_ok(values);
#else
    return lutils::io_error(ENOTSUP);
#endif
}
