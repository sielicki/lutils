// SPDX-License-Identifier: Apache-2.0
#include "../ffi.hpp"
#include <array>
#include <dlfcn.h>
#include <fcntl.h>
#include <memory>

namespace {
using Arg = b_lean_obj_arg;

lean_obj_res failZip(const char *message) noexcept {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

bool selected(Arg names, const char *path) noexcept {
    auto count = lean_array_size(names);
    if (!count) return true;
    for (size_t i = 0; i < count; ++i) {
        if (!std::strcmp(path, lean_string_cstr(lean_array_get_core(names, i)))) return true;
    }
    return false;
}

#define ZIP_SYMBOL(ret, name, args) \
    auto name = reinterpret_cast<ret (*) args>(dlsym(lib.get(), #name)); \
    if (!name) return failZip("missing libarchive function " #name)

lean_obj_res readZip(lutils::BorrowedFd file, Arg names, bool output) noexcept {
    std::unique_ptr<void, int (*)(void *)> lib(
        dlopen("libarchive.so.13", RTLD_NOW | RTLD_LOCAL), dlclose);
    if (!lib) return failZip("unzip requires libarchive.so.13");
    ZIP_SYMBOL(void *, archive_read_new, (void));
    ZIP_SYMBOL(int, archive_read_free, (void *));
    ZIP_SYMBOL(int, archive_read_support_format_zip, (void *));
    ZIP_SYMBOL(int, archive_read_open_fd, (void *, int, size_t));
    ZIP_SYMBOL(int, archive_read_next_header, (void *, void **));
    ZIP_SYMBOL(const char *, archive_entry_pathname, (void *));
    ZIP_SYMBOL(ssize_t, archive_read_data, (void *, void *, size_t));
    std::unique_ptr<void, decltype(archive_read_free)> reader(archive_read_new(), archive_read_free);
    std::array<uint8_t, 32768> buffer;
    if (!reader || archive_read_support_format_zip(reader.get()) ||
        archive_read_open_fd(reader.get(), file.value, buffer.size()))
        return failZip("cannot open ZIP archive");
    for (;;) {
        void *entry = nullptr;
        int status = archive_read_next_header(reader.get(), &entry);
        if (status == 1) return lutils::io_done(); // ARCHIVE_EOF
        if (status != 0) return failZip("invalid ZIP header");
        auto path = archive_entry_pathname(entry);
        if (!path) return failZip("invalid ZIP filename");
        if (!selected(names, path)) continue;
        for (;;) {
            auto n = archive_read_data(reader.get(), buffer.data(), buffer.size());
            if (n < 0) return failZip("invalid ZIP data");
            if (!n) break;
            if (output) {
                auto result = lutils::write_all({STDOUT_FILENO},
                    std::span(buffer).first(static_cast<size_t>(n)));
                if (!result) return lutils::io_error(result.error().code);
            }
        }
    }
}
#undef ZIP_SYMBOL
} // namespace

// No member name is opened or otherwise used as a filesystem path.
extern "C" lean_obj_res lu_read_zip(Arg file, Arg names, uint8_t output) noexcept {
    auto path = lean_string_cstr(file);
    if (!std::strcmp(path, "-")) return readZip({STDIN_FILENO}, names, output);
    auto fd = lutils::OwnedFd::adopt(::open(path, O_RDONLY));
    if (!fd) return lutils::io_error(fd.error().code);
    return readZip(fd->borrow(), names, output);
}
