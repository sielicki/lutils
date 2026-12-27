// SPDX-License-Identifier: Apache-2.0
#include <lean/lean.h>
#include <cerrno>
#include <cstring>
#include <unistd.h>

// A single read can return a short block while a writer keeps the pipe
// open. The buffered Lean stream would wait for a full block or EOF.
extern "C" lean_obj_res lu_pipe_chunk() noexcept {
    constexpr size_t capacity = 4096;
    auto bytes = lean_alloc_sarray(1, 0, capacity);
    ssize_t count;
    do {
        count = ::read(STDIN_FILENO, lean_sarray_cptr(bytes), capacity);
    } while (count < 0 && errno == EINTR);
    if (count < 0) {
        int error = errno;
        lean_dec(bytes);
        auto message = lean_mk_string(std::strerror(error));
        return lean_io_result_mk_error(lean_mk_io_user_error(message));
    }
    lean_sarray_set_size(bytes, static_cast<size_t>(count));
    return lean_io_result_mk_ok(bytes);
}
