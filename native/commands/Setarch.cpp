// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#ifdef __linux__
#include <sys/personality.h>
#endif

extern "C" lean_obj_res lu_setarch_exec(uint8_t compat32, b_lean_obj_arg args) noexcept {
#ifdef __linux__
    return lutils::exec_command(args, [compat32]() -> lutils::Result<void> {
        if (::personality(compat32 ? PER_LINUX32 : PER_LINUX) < 0)
            return lutils::failure();
        return {};
    });
#else
    return lutils::io_error(ENOTSUP);
#endif
}
