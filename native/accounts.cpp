// SPDX-License-Identifier: Apache-2.0
#include "posix.hpp"
#include "ffi.hpp"
#ifdef __linux__
#include <stddef.h>
#include <utmpx.h>
#endif

namespace {
Result id_result(uint32_t id) noexcept { return lean_io_result_mk_ok(lean_box_uint32(id)); }

Result optional_name(const char *name) noexcept {
    if (!name) return lean_io_result_mk_ok(lean_box(0));
    auto some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_mk_string(name));
    return lean_io_result_mk_ok(some);
}

// Copy the borrowed NSS result into Posix.Account before the next lookup.
Result account(const passwd *pw) noexcept {
    auto row = lean_alloc_ctor(0, 5, 0);
    lean_ctor_set(row, 0, lean_mk_string(pw->pw_name));
    lean_ctor_set(row, 1, lean_mk_string(pw->pw_gecos ? pw->pw_gecos : ""));
    lean_ctor_set(row, 2, lean_mk_string(pw->pw_dir));
    lean_ctor_set(row, 3, lean_mk_string(pw->pw_shell));
    lean_ctor_set(row, 4, lean_uint64_to_nat(pw->pw_gid));
    return lean_io_result_mk_ok(row);
}
}

extern "C" {
Result lu_login_name() noexcept {
    const char *login = getlogin();
    return login ? text(login) : failure("no login name");
}

Result lu_host_id() noexcept { return id_result(static_cast<uint32_t>(gethostid())); }
Result lu_effective_uid() noexcept { return id_result(geteuid()); }
Result lu_effective_gid() noexcept { return id_result(getegid()); }

Result lu_user_id(Arg name) noexcept {
    auto pw = getpwnam(lean_string_cstr(name));
    return pw ? id_result(pw->pw_uid) : failure("unknown user");
}

Result lu_group_id(Arg name) noexcept {
    auto gr = getgrnam(lean_string_cstr(name));
    return gr ? id_result(gr->gr_gid) : failure("unknown group");
}

Result lu_user_name(uint32_t uid) noexcept {
    auto pw = getpwuid(uid);
    return optional_name(pw ? pw->pw_name : nullptr);
}

Result lu_group_name(uint32_t gid) noexcept {
    auto gr = getgrgid(gid);
    return optional_name(gr ? gr->gr_name : nullptr);
}

Result lu_groups() noexcept {
    int n = getgroups(0, nullptr);
    if (n < 0) return sys_error();
    auto ids = static_cast<gid_t *>(calloc(static_cast<size_t>(n) + 1, sizeof(gid_t)));
    if (!ids) return failure("out of memory");
    int count = getgroups(n, ids);
    if (count < 0 || count > n) {
        free(ids);
        return failure("cannot get group list");
    }
    auto groups = lean_mk_empty_array();
    for (int i = 0; i < count; ++i)
        groups = lean_array_push(groups, lean_box_uint32(ids[i]));
    free(ids);
    return lean_io_result_mk_ok(groups);
}

Result lu_account_info(Arg name) noexcept {
    auto pw = getpwnam(lean_string_cstr(name));
    return pw ? account(pw) : failure("unknown user");
}

Result lu_current_account() noexcept {
    auto pw = getpwuid(getuid());
    return pw ? account(pw) : failure("unknown current account");
}

Result lu_matching_ids() noexcept {
    return lean_io_result_mk_ok(lean_box(getuid() == geteuid() && getgid() == getegid()));
}

Result lu_set_gid(uint32_t gid) noexcept { return setgid(gid) ? sys_error() : done(); }

Result lu_set_env(Arg key, Arg value) noexcept {
    return setenv(lean_string_cstr(key), lean_string_cstr(value), 1) ? sys_error() : done();
}

Result lu_exec_account(Arg path, Arg args, Arg env) noexcept {
    auto argv = lutils::borrow_strings(args);
    if (!argv) return sys_error();
    if (!argv[0]) return failure("missing command");
    if (lean_is_scalar(env)) {
        execv(lean_string_cstr(path), argv.get());
    } else {
        auto envp = lutils::borrow_strings(lean_ctor_get(env, 0));
        if (!envp) return sys_error();
        execve(lean_string_cstr(path), argv.get(), envp.get());
        return sys_error();
    }
    return sys_error();
}

// utmpx ABI details differ even between Linux architectures.
Result lu_utmp_layout() noexcept {
#ifdef __linux__
    static_assert(RUN_LVL == 1 && USER_PROCESS == 7);
    constexpr size_t fields[] = {
        sizeof(utmpx), __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__,
        offsetof(utmpx, ut_type), sizeof(utmpx::ut_type),
        offsetof(utmpx, ut_pid), sizeof(utmpx::ut_pid),
        offsetof(utmpx, ut_user), sizeof(utmpx::ut_user),
        offsetof(utmpx, ut_line), sizeof(utmpx::ut_line),
        offsetof(utmpx, ut_host), sizeof(utmpx::ut_host),
        offsetof(utmpx, ut_tv.tv_sec), sizeof(utmpx::ut_tv.tv_sec)
    };
    auto layout = lean_mk_empty_array();
    for (auto n : fields) layout = lean_array_push(layout, lean_box(n));
    return lean_io_result_mk_ok(layout);
#else
    return failure("Linux utmpx records required");
#endif
}
}
