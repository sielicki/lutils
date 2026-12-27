// SPDX-License-Identifier: Apache-2.0
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <lean/lean.h>
#include <cerrno>
#include <cstring>
#include <memory>
#include <sys/socket.h>
#include <netdb.h>
#include <unistd.h>

static lean_obj_res failure(const char *message) noexcept {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

extern "C" lean_obj_res lu_canonical_hostname() noexcept {
    char host[256] {};
    if (gethostname(host, sizeof host - 1)) return failure(std::strerror(errno));
    addrinfo hints {};
    hints.ai_flags = AI_CANONNAME;
    hints.ai_family = AF_INET;
    addrinfo *list = nullptr;
    int status = getaddrinfo(host, nullptr, &hints, &list);
    if (status != 0) return failure(gai_strerror(status));
    std::unique_ptr<addrinfo, decltype(&freeaddrinfo)> info(list, freeaddrinfo);
    auto name = info && info->ai_canonname ? info->ai_canonname : host;
    return lean_io_result_mk_ok(lean_mk_string(name));
}
