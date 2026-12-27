// SPDX-License-Identifier: Apache-2.0
#include "native/fd.hpp"
#include <array>
#include <cassert>
#include <fcntl.h>
#include <type_traits>

using namespace lutils;
static_assert(!std::is_copy_constructible_v<OwnedFd>);
static_assert(!std::is_copy_assignable_v<OwnedFd>);
static_assert(!std::is_convertible_v<int, BorrowedFd>);
static_assert(std::is_nothrow_move_constructible_v<OwnedFd>);

int main() {
    errno = EACCES;
    auto invalid = OwnedFd::adopt(-1);
    assert(!invalid && invalid.error().code == EACCES);

    int ends[2];
    assert(pipe(ends) == 0);
    auto input = OwnedFd::adopt(ends[0]);
    assert(input);
    {
        auto output = OwnedFd::adopt(ends[1]);
        assert(output);
        auto owner = std::move(*output);
        assert(!output->close());
        std::array<std::uint8_t, 4> bytes{0, 255, 1, 0};
        assert(write_all(owner.borrow(), {}));
        assert(write_all(owner.borrow(), bytes));
        auto rejected = write_all(input->borrow(), bytes);
        assert(!rejected && rejected.error().code == EBADF);
        decltype(bytes) readback{};
        assert(read(input->borrow().value, readback.data(), readback.size()) == 4);
        assert(readback == bytes);
        errno = EINVAL;
    }
    assert(errno == EINVAL);
    char byte;
    assert(read(ends[0], &byte, 1) == 0); // last writer closed at scope exit
    auto replacement = OwnedFd::adopt(dup(ends[0]));
    assert(replacement);
    int copy = replacement->borrow().value;
    *input = std::move(*replacement);
    assert(fcntl(ends[0], F_GETFD) == -1 && errno == EBADF);
    assert(input->close());
    assert(dup2(STDERR_FILENO, copy) == copy);
    assert(!input->close());
    assert(fcntl(copy, F_GETFD) >= 0);
    assert(close(copy) == 0);
}
