// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#include <signal.h>

extern "C" lean_obj_res lu_tee_ignore_interrupts() noexcept {
    if (::signal(SIGINT, SIG_IGN) == SIG_ERR) return lutils::io_error();
    return lutils::io_done();
}
