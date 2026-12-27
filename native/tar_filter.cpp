// SPDX-License-Identifier: Apache-2.0
#include <lean/lean.h>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <memory>
#include <span>
#include <sys/stat.h>
#include <unistd.h>

namespace {
using Result = lean_obj_res;
using Arg = b_lean_obj_arg;
using Bytes = std::span<const uint8_t>;
using Filter = int (*)(void *);

struct Release {
    void operator()(lean_object *obj) const noexcept { lean_dec(obj); }
};
using Buffer = std::unique_ptr<lean_object, Release>;

Result failure(const char *message) noexcept {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

// Load only the requested in-process compression filter. ARCHIVE_WARN can
// indicate an external fallback, which we deliberately decline. Uncompressed
// archives have no dependency on libarchive or command-line codecs.
#define LOAD(ret, name, args) \
    auto name = reinterpret_cast<ret (*) args>(dlsym(lib, #name)); \
    if (!name) return failure("missing libarchive function " #name)

Result decompress(void *lib, Filter filter, Bytes source) noexcept {
    LOAD(void *, archive_read_new, (void));
    LOAD(int, archive_read_support_format_raw, (void *));
    LOAD(int, archive_read_support_format_empty, (void *));
    LOAD(int, archive_read_open_memory, (void *, const void *, size_t));
    LOAD(int, archive_read_next_header, (void *, void **));
    LOAD(ssize_t, archive_read_data, (void *, void *, size_t));
    LOAD(int, archive_read_free, (void *));
    std::unique_ptr<void, decltype(archive_read_free)> reader(archive_read_new(), archive_read_free);
    void *entry = nullptr;
    if (!reader) return failure("cannot create decompressor");
    if (filter(reader.get()) || archive_read_support_format_raw(reader.get()) ||
        archive_read_support_format_empty(reader.get()) ||
        archive_read_open_memory(reader.get(), source.data(), source.size())) {
        return failure("cannot open compressed archive");
    }
    int status = archive_read_next_header(reader.get(), &entry);
    if (status == 1) return lean_io_result_mk_ok(lean_alloc_sarray(1, 0, 0)); // ARCHIVE_EOF
    if (status) return failure("cannot read compressed stream");
    size_t used = 0, capacity = 65536;
    Buffer out(lean_alloc_sarray(1, 0, capacity));
    for (;;) {
        ssize_t n = archive_read_data(reader.get(), lean_sarray_cptr(out.get()) + used, capacity - used);
        if (n < 0 || static_cast<size_t>(n) > capacity - used) {
            return failure("cannot decompress archive");
        }
        if (!n) break;
        used += n;
        if (used == capacity) {
            if (capacity > SIZE_MAX / 2) return failure("archive is too large");
            capacity *= 2;
            lean_object *next = lean_alloc_sarray(1, 0, capacity);
            std::memcpy(lean_sarray_cptr(next), lean_sarray_cptr(out.get()), used);
            out.reset(next);
        }
    }
    lean_sarray_set_size(out.get(), used);
    return lean_io_result_mk_ok(out.release());
}

Result compress_bytes(void *lib, Filter filter, Bytes source) noexcept {
    LOAD(void *, archive_write_new, (void));
    LOAD(int, archive_write_set_format_raw, (void *));
    LOAD(int, archive_write_open_memory, (void *, void *, size_t, size_t *));
    LOAD(int, archive_write_header, (void *, void *));
    LOAD(ssize_t, archive_write_data, (void *, const void *, size_t));
    LOAD(int, archive_write_close, (void *));
    LOAD(int, archive_write_free, (void *));
    LOAD(void *, archive_entry_new, (void));
    LOAD(void, archive_entry_set_size, (void *, int64_t));
    LOAD(void, archive_entry_set_pathname, (void *, const char *));
    LOAD(void, archive_entry_set_filetype, (void *, unsigned int));
    LOAD(void, archive_entry_free, (void *));
    size_t size = source.size();
    if (size > SIZE_MAX / 2) return failure("archive is too large");
    // If archive_write_header fails, freeing the writer may still flush bytes.
    // Its output buffer and size pointer must outlive it on every path.
    size_t capacity = size + size / 10 + 65536, used = 0;
    Buffer out(lean_alloc_sarray(1, 0, capacity));
    std::unique_ptr<void, decltype(archive_write_free)> writer(archive_write_new(), archive_write_free);
    if (!writer) return failure("cannot create compressor");
    std::unique_ptr<void, decltype(archive_entry_free)> entry(archive_entry_new(), archive_entry_free);
    if (!entry) {
        return failure("cannot create archive entry");
    }
    archive_entry_set_filetype(entry.get(), S_IFREG);
    archive_entry_set_pathname(entry.get(), "data.tar");
    archive_entry_set_size(entry.get(), size);
    bool error = filter(writer.get()) || archive_write_set_format_raw(writer.get()) ||
        archive_write_open_memory(writer.get(), lean_sarray_cptr(out.get()), capacity, &used) ||
        archive_write_header(writer.get(), entry.get()) ||
        archive_write_data(writer.get(), source.data(), size) != static_cast<ssize_t>(size) ||
        archive_write_close(writer.get());
    writer.reset();
    if (error || used > capacity) {
        return failure("cannot compress archive");
    }
    lean_sarray_set_size(out.get(), used);
    return lean_io_result_mk_ok(out.release());
}

#undef LOAD
} // namespace

extern "C" Result lu_tar_filter(Arg input, uint8_t codec, uint8_t encode) noexcept {
    Bytes source{lean_sarray_cptr(input), lean_sarray_size(input)};
    static const char *filters[] = {"none", "gzip", "bzip2", "xz", "zstd"};
    if (!codec || codec >= sizeof filters / sizeof filters[0]) return failure("unknown filter");
    std::unique_ptr<void, int (*)(void *)> lib(
        dlopen("libarchive.so.13", RTLD_NOW | RTLD_LOCAL), dlclose);
    if (!lib) return failure("compressed tar needs libarchive.so.13");
    char name[80];
    std::snprintf(name, sizeof name, "archive_%s_filter_%s",
             encode ? "write_add" : "read_support", filters[codec]);
    auto filter = reinterpret_cast<Filter>(dlsym(lib.get(), name));
    if (!filter) return failure("missing compression filter");
    return encode ? compress_bytes(lib.get(), filter, source) : decompress(lib.get(), filter, source);
}
