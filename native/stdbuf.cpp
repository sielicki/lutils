// SPDX-License-Identifier: Apache-2.0
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern "C" uint8_t lu_stdbuf_step(uint8_t state, uint64_t size, uint64_t byte);
extern "C" uint64_t lu_stdbuf_value(uint64_t size, uint64_t byte);
extern "C" uint8_t lu_stdbuf_mode(uint8_t state, uint8_t output, uint64_t size, uint64_t limit);

static void configure(FILE *stream, const char *variable, bool output) noexcept {
    const char *text = getenv(variable);
    if (!text) return;
    uint8_t state = 0;
    uint64_t size = 0;
    for (; *text; ++text) {
        const auto byte = static_cast<unsigned char>(*text);
        state = lu_stdbuf_step(state, size, byte);
        size = lu_stdbuf_value(size, byte);
    }
    switch (lu_stdbuf_mode(state, output, size, PTRDIFF_MAX)) {
    case 1: setvbuf(stream, nullptr, _IONBF, 0); break;
    case 2: setvbuf(stream, nullptr, _IOLBF, 0); break;
    case 3:
        const auto count = static_cast<size_t>(size);
        auto *buffer = static_cast<char *>(malloc(count));
        // On success libc can use this storage through the final stream flush.
        if (buffer && setvbuf(stream, buffer, _IOFBF, count)) free(buffer);
    }
}

__attribute__((constructor)) static void configure_stdio() noexcept {
    const int saved = errno;
    configure(stdin, "_STDBUF_I", false);
    configure(stdout, "_STDBUF_O", true);
    configure(stderr, "_STDBUF_E", true);
    errno = saved;
}
