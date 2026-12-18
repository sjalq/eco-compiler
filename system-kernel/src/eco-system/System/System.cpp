//===- System.cpp - eco/system kernel module System (bodies) --------------===//
//
// The arguments are the guest argv when a host set one with `eco_set_guest_argv` (a program run by `eco-run`).
// Otherwise they are read from the operating system rather than from what `main` was given, so they are the full
// C argv of the process wherever the program was started from: /proc/self/cmdline on Linux,
// `_NSGetArgc`/`_NSGetArgv` on macOS and `__argc`/`__argv` on Windows. Elsewhere the list is empty.
//
//===----------------------------------------------------------------------===//

#include "eco-system/System/System.hpp"
#include "eco-system/System/SystemManager.hpp"

#include "eco-system/Stream/Stream.hpp"
#include "eco-system/Stream/StreamTable.hpp"
#include "allocator/RuntimeExports.h"

#include <cerrno>
#include <chrono>
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <limits>
#include <string>
#include <utility>
#include <vector>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include "platform/PlatformPaths.hpp"
#include <process.h>
#endif
#if defined(__APPLE__)
#include <crt_externs.h>
#include <ctime>
#include <libproc.h>
#include <mach-o/dyld.h>
#include <sys/param.h>
#include <sys/proc.h>
#include <sys/sysctl.h>
#endif
#if !defined(_WIN32)
#include <csignal>
#include <unistd.h>
#endif

#if !defined(_WIN32) && !defined(__APPLE__)
extern char** environ;
#endif

namespace Eco::System {

namespace {

// --- Platform facts (no allocation) -----------------------------------------

// Returns Node's `process.platform` spelling for the platform this file is compiled for, or "unknown".
const char* platformName() {
#if defined(_WIN32)
    return "win32";
#elif defined(__APPLE__)
    return "darwin";
#elif defined(__linux__)
    return "linux";
#elif defined(__FreeBSD__)
    return "freebsd";
#elif defined(__OpenBSD__)
    return "openbsd";
#elif defined(__sun)
    return "sunos";
#elif defined(_AIX)
    return "aix";
#else
    return "unknown";
#endif
}

// Returns Node's `process.arch` spelling for the architecture this file is compiled for, or "unknown".
const char* archName() {
#if defined(__x86_64__) || defined(_M_X64)
    return "x64";
#elif defined(__aarch64__) || defined(_M_ARM64)
    return "arm64";
#elif defined(__i386__) || defined(_M_IX86)
    return "ia32";
#elif defined(__arm__) || defined(_M_ARM)
    return "arm";
#elif defined(__powerpc64__)
    return "ppc64";
#elif defined(__powerpc__)
    return "ppc";
#elif defined(__s390x__)
    return "s390x";
#elif defined(__s390__)
    return "s390";
#elif defined(__mips__) && defined(__MIPSEL__)
    return "mipsel";
#elif defined(__mips__)
    return "mips";
#elif defined(__riscv) && __riscv_xlen == 64
    return "riscv64";
#else
    return "unknown";
#endif
}

// Returns the path of the running executable, or "" if it cannot be read. On macOS the path is resolved
// with `realpath`, falling back to the unresolved one; on Linux it is the /proc/self/exe link; on Windows
// it is GetModuleFileNameW's answer (eco::platform::currentExecutablePath); on other platforms it is
// always "".
std::string applicationPath() {
#if defined(__APPLE__)
    uint32_t size = 0;
    _NSGetExecutablePath(nullptr, &size);
    std::string raw(size, '\0');
    if (_NSGetExecutablePath(raw.data(), &size) != 0) return "";
    raw.resize(std::char_traits<char>::length(raw.c_str()));
    char resolved[PATH_MAX];
    if (::realpath(raw.c_str(), resolved)) return resolved;
    return raw;
#elif defined(_WIN32)
    return eco::platform::currentExecutablePath();
#elif defined(__linux__)
    std::vector<char> buf(PATH_MAX);
    for (;;) {
        ssize_t n = ::readlink("/proc/self/exe", buf.data(), buf.size());
        if (n < 0) return "";
        if (static_cast<size_t>(n) < buf.size()) return std::string(buf.data(), static_cast<size_t>(n));
        buf.resize(buf.size() * 2);
    }
#else
    return "";
#endif
}

// Returns the program's command-line arguments: the guest argv set with `eco_set_guest_argv` when one is set;
// otherwise the process's, /proc/self/cmdline on Linux, `_NSGetArgc`/`_NSGetArgv` on macOS, `__argc`/`__argv`
// on Windows, and an empty list elsewhere. On Linux an unreadable /proc/self/cmdline gives an empty list.
std::vector<std::string> processArgs() {
    std::vector<std::string> out;
    if (eco::guestArgv(out)) return out;   // eco-run's guest argv (plans/eco-run-jit-02-program-start.md)
#if defined(__APPLE__)
    int argc = *_NSGetArgc();
    char** argv = *_NSGetArgv();
    for (int i = 0; i < argc; ++i) out.emplace_back(argv[i] ? argv[i] : "");
#elif defined(__linux__)
    std::ifstream in("/proc/self/cmdline", std::ios::binary);
    std::string all((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    size_t start = 0;
    while (start < all.size()) {
        size_t end = all.find('\0', start);
        if (end == std::string::npos) end = all.size();
        out.emplace_back(all, start, end - start);
        start = end + 1;
    }
#elif defined(_WIN32)
    for (int i = 0; i < __argc; ++i) out.emplace_back(__argv[i] ? __argv[i] : "");
#endif
    return out;
}

// Returns the process's environment block, a null-terminated array of "name=value" strings.
char** environment() {
#if defined(__APPLE__)
    return *_NSGetEnviron();
#elif defined(_WIN32)
    return _environ;
#else
    return environ;
#endif
}

enum class PidProbeState {
    Alive,
    Dead,
    Unknown,
};

#if defined(__APPLE__)
// Formats `sec` in C/UTC locale matching `LC_ALL=C TZ=UTC /bin/ps -o lstart=`.
std::string formatUtcLstart(time_t sec) {
    struct tm tm;
    if (!::gmtime_r(&sec, &tm) || tm.tm_wday < 0 || tm.tm_wday >= 7 || tm.tm_mon < 0 || tm.tm_mon >= 12) {
        return {};
    }
    static constexpr const char* kWeekdays[7] = {"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};
    static constexpr const char* kMonths[12] = {
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    };
    char buf[64];
    int n = std::snprintf(buf, sizeof(buf), "%s %s %2d %02d:%02d:%02d %04d",
                          kWeekdays[tm.tm_wday], kMonths[tm.tm_mon], tm.tm_mday,
                          tm.tm_hour, tm.tm_min, tm.tm_sec, tm.tm_year + 1900);
    if (n > 0 && static_cast<size_t>(n) < sizeof(buf)) {
        return std::string(buf, static_cast<size_t>(n));
    }
    return {};
}

// Queries a macOS process's start token without allocating on the Elm heap. Sets `state` to:
//   - `Alive` when a live (non-zombie) process exists (empty token if start time is unreadable);
//   - `Dead` when no process exists or the process is a zombie (`SZOMB`).
std::string darwinProcessStart(pid_t pid, PidProbeState& state) {
    // Try sysctl KERN_PROC_PID first: reads BSD kinfo_proc without task-port restrictions
    // (works for own process, children, and root-owned processes like PID 1, matching /bin/ps).
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
    struct kinfo_proc kp {};
    size_t sz = sizeof(kp);
    if (::sysctl(mib, 4, &kp, &sz, nullptr, 0) == 0 && sz == sizeof(kp)) {
        if (kp.kp_proc.p_stat == SZOMB) {
            state = PidProbeState::Dead;
            return {};
        }
        state = PidProbeState::Alive;
        return formatUtcLstart(kp.kp_proc.p_starttime.tv_sec);
    }
    // Fall back to proc_pidinfo if sysctl did not return an entry.
    struct proc_bsdinfo info {};
    if (::proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) == static_cast<int>(sizeof(info))) {
        if (info.pbi_status == SZOMB) {
            state = PidProbeState::Dead;
            return {};
        }
        state = PidProbeState::Alive;
        return formatUtcLstart(static_cast<time_t>(info.pbi_start_tvsec));
    }
    // Confirm liveness with kill(pid, 0) so an EPERM-restricted live process is not misclassified as dead.
    if (::kill(pid, 0) == 0 || errno == EPERM) {
        state = PidProbeState::Alive;
        return {};
    }
    state = PidProbeState::Dead;
    return {};
}
#elif defined(__linux__)
// Parses a Linux `/proc/<pid>/stat` file. Sets `state` to:
//   - `Dead` when field 3 (process state) is `Z` (zombie) or `X`/`x` (dead);
//   - `Alive` with `"ticks:<field22>"` when live and field 22 is present;
//   - `Unknown` when unreadable or malformed (so callers can fall back to `kill(pid, 0)`).
std::string parseLinuxProcStatStart(const std::string& path, PidProbeState& state) {
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        state = PidProbeState::Unknown;
        return {};
    }
    std::string line((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    size_t rparen = line.rfind(')');
    if (rparen == std::string::npos) {
        state = PidProbeState::Unknown;
        return {};
    }
    size_t pos = rparen + 1;
    // Field 3 (state) is the 1st token after ')'; field 22 (starttime) is the 20th token after ')'.
    int token = 0;
    while (pos < line.size()) {
        while (pos < line.size() && (line[pos] == ' ' || line[pos] == '\t' || line[pos] == '\n' || line[pos] == '\r'))
            ++pos;
        if (pos >= line.size()) break;
        size_t end = pos;
        while (end < line.size() && line[end] != ' ' && line[end] != '\t' && line[end] != '\n' && line[end] != '\r')
            ++end;
        ++token;
        if (token == 1) {
            if (end == pos + 1 && (line[pos] == 'Z' || line[pos] == 'X' || line[pos] == 'x')) {
                state = PidProbeState::Dead;
                return {};
            }
        } else if (token == 20) {
            state = PidProbeState::Alive;
            return "ticks:" + line.substr(pos, end - pos);
        }
        pos = end;
    }
    state = PidProbeState::Unknown;
    return {};
}
#endif

// Returns `( pid, startTime )` for the current OS process without allocating on the Elm heap.
// On macOS, `startTime` is formatted in C/UTC locale matching `LC_ALL=C TZ=UTC ps -o lstart=`.
// On Linux, `startTime` is `"ticks:<field22>"` from `/proc/self/stat`. Elsewhere `startTime` is `""`.
std::pair<int64_t, std::string> currentProcessIdentity() {
#if defined(__APPLE__)
    pid_t pid = ::getpid();
    PidProbeState state = PidProbeState::Alive;
    std::string start = darwinProcessStart(pid, state);
    return {static_cast<int64_t>(pid), std::move(start)};
#elif defined(__linux__)
    pid_t pid = ::getpid();
    PidProbeState state = PidProbeState::Unknown;
    return {static_cast<int64_t>(pid), parseLinuxProcStatStart("/proc/self/stat", state)};
#elif defined(_WIN32)
    return {static_cast<int64_t>(::_getpid()), std::string()};
#else
    return {static_cast<int64_t>(::getpid()), std::string()};
#endif
}

// Probes OS process `pid` without allocating on the Elm heap.
// Returns `{ pid, startTime }` when a live (non-zombie) process exists (with `startTime` empty if unavailable or
// unreadable due to permissions), or `{ 0, "" }` when `pid <= 0`, out of range, zombie, or no such process exists.
std::pair<int64_t, std::string> processIdentityForPid(int64_t pid) {
#if defined(__APPLE__)
    if (pid <= 0 || pid > static_cast<int64_t>(std::numeric_limits<pid_t>::max())) {
        return {0, {}};
    }
    PidProbeState state = PidProbeState::Dead;
    std::string start = darwinProcessStart(static_cast<pid_t>(pid), state);
    if (state != PidProbeState::Alive) return {0, {}};
    return {pid, std::move(start)};
#elif defined(__linux__)
    if (pid <= 0 || pid > static_cast<int64_t>(std::numeric_limits<pid_t>::max())) {
        return {0, {}};
    }
    PidProbeState state = PidProbeState::Unknown;
    std::string start = parseLinuxProcStatStart("/proc/" + std::to_string(pid) + "/stat", state);
    if (state == PidProbeState::Dead) {
        return {0, {}};
    }
    if (state == PidProbeState::Alive) {
        return {pid, std::move(start)};
    }
    // /proc/<pid>/stat may be unreadable under hidepid or unmounted /proc; check kill(pid, 0)
    // so a live process is never misclassified as dead.
    if (::kill(static_cast<pid_t>(pid), 0) == 0 || errno == EPERM) {
        return {pid, {}};
    }
    return {0, {}};
#elif defined(_WIN32)
    if (pid <= 0 || pid > static_cast<int64_t>(std::numeric_limits<DWORD>::max())) {
        return {0, {}};
    }
    HANDLE h = ::OpenProcess(SYNCHRONIZE, FALSE, static_cast<DWORD>(pid));
    if (h != nullptr) {
        DWORD waitRes = ::WaitForSingleObject(h, 0);
        ::CloseHandle(h);
        if (waitRes == WAIT_TIMEOUT) return {pid, {}};
        return {0, {}};
    }
    if (::GetLastError() == ERROR_ACCESS_DENIED) {
        return {pid, {}};
    }
    return {0, {}};
#else
    if (pid <= 0 || pid > static_cast<int64_t>(std::numeric_limits<pid_t>::max())) {
        return {0, {}};
    }
    if (::kill(static_cast<pid_t>(pid), 0) == 0 || errno == EPERM) {
        return {pid, {}};
    }
    return {0, {}};
#endif
}

// --- Stdio pairs --------------------------------------------------------------

// Writes the ids of the stdin, stdout and stderr stream pairs to `ids`. The pairs are made, without taking
// ownership of fds 0 to 2, and pinned when the cache is from an older heap generation (a heap reset clears
// the stream table) or any cached id is no longer in the table; otherwise the cached ids are reused. Eco
// thread only: the cache is an unguarded function static.
void stdioIds(int64_t ids[3]) {
    struct Cache {
        uint64_t gen = 0;
        bool made = false;
        int64_t ids[3] = {0, 0, 0};
    };
    static Cache c;
    auto& table = streamTable();
    uint64_t g = Allocator::instance().heapGeneration();
    bool valid = c.made && c.gen == g;
    for (int i = 0; valid && i < 3; ++i) valid = table.find(c.ids[i]) != nullptr;
    if (!valid) {
        c.ids[0] = createFdSource(0, /*owns=*/false, "stdio");
        c.ids[1] = createFdSink(1, /*owns=*/false, "stdio");
        c.ids[2] = createFdSink(2, /*owns=*/false, "stdio");
        for (int i = 0; i < 3; ++i) pinStream(c.ids[i]);
        c.gen = g;
        c.made = true;
    }
    for (int i = 0; i < 3; ++i) ids[i] = c.ids[i];
}

// --- Builders (eco thread) ------------------------------------------------------

// Builds an Elm `List String` of `items`, in order.
HPointer stringList(const std::vector<std::string>& items) {
    std::vector<HPointer> ptrs(items.size(), alloc::listNil());
    auto& rs = Allocator::instance().getRootSet();
    size_t saved = rs.stackRangePoint();
    rs.pushStackRootRange(ptrs.data(), ptrs.size(), ~0ULL);
    for (size_t i = 0; i < items.size(); ++i) {
        ptrs[i] = alloc::allocStringFromUTF8(items[i]);
    }
    HPointer list = alloc::listFromPointers(ptrs);
    rs.restoreStackRangePoint(saved);
    return list;
}

// Builds an Elm `List ( String, String )` of `items`, in order.
HPointer stringPairList(const std::vector<std::pair<std::string, std::string>>& items) {
    std::vector<HPointer> ptrs(items.size(), alloc::listNil());
    auto& rs = Allocator::instance().getRootSet();
    size_t saved = rs.stackRangePoint();
    rs.pushStackRootRange(ptrs.data(), ptrs.size(), ~0ULL);
    for (size_t i = 0; i < items.size(); ++i) {
        ptrs[i] = alloc::allocStringFromUTF8(items[i].first);   // rooted in the range
        HPointer value = alloc::allocStringFromUTF8(items[i].second);
        // `value` is fresh and goes straight into tuple2, which roots its boxed fields.
        ptrs[i] = alloc::tuple2(alloc::boxed(ptrs[i]), alloc::boxed(value), 0);
    }
    HPointer list = alloc::listFromPointers(ptrs);
    rs.restoreStackRangePoint(saved);
    return list;
}

// Returns the value of the boxed Int `captured`.
int64_t payloadInt(HPointer captured) {
    return static_cast<ElmInt*>(Allocator::resolveFast(captured))->value;
}

} // namespace

HPointer systemEnvironmentNow() {
    // Everything that does not allocate on the heap is gathered first.
    std::string plat = platformName();
    std::string arch = archName();
    std::string app = applicationPath();
    std::vector<std::string> args = processArgs();
    int64_t startMillis = std::chrono::duration_cast<std::chrono::milliseconds>(
                              std::chrono::system_clock::now().time_since_epoch())
                              .count();
    int64_t ids[3];
    stdioIds(ids);

    HPointer platHP = alloc::allocStringFromUTF8(plat);
    HPointer archHP = alloc::listNil(), appHP = alloc::listNil();
    HPointer names = alloc::listNil(), argList = alloc::listNil(), argsTime = alloc::listNil();
    Elm::StackRootGuard g({&platHP, &archHP, &appHP, &names, &argList, &argsTime});
    archHP = alloc::allocStringFromUTF8(arch);
    appHP = alloc::allocStringFromUTF8(app);
    names = alloc::tuple3(alloc::boxed(platHP), alloc::boxed(archHP),
                          alloc::boxed(appHP), 0);
    argList = stringList(args);
    // ( List String, Int ): slot 1 unboxed (2 bits per slot, so mask 0x4).
    argsTime = alloc::tuple2(alloc::boxed(argList), alloc::unboxedInt(startMillis), 0x4);
    HPointer stdio = alloc::tuple3(alloc::unboxedInt(ids[0]), alloc::unboxedInt(ids[1]),
                                   alloc::unboxedInt(ids[2]), 0x15);
    // `stdio` is fresh and goes straight into tuple3, which roots its boxed fields.
    return alloc::tuple3(alloc::boxed(names), alloc::boxed(argsTime), alloc::boxed(stdio), 0);
}

HPointer systemEnvironmentBody(HPointer /*captured*/) {
    ECO_SYSTEM_BODY_GUARD(Never,
        return succeed(systemEnvironmentNow());
    )
}

HPointer systemGetEnvironmentVariablesBody(HPointer /*captured*/) {
    ECO_SYSTEM_BODY_GUARD(Never,
        std::vector<std::pair<std::string, std::string>> vars;
        if (char** env = environment()) {
            for (char** e = env; *e; ++e) {
                std::string entry(*e);
                size_t eq = entry.find('=');
                if (eq == std::string::npos) {
                    vars.emplace_back(entry, std::string());
                } else {
                    vars.emplace_back(entry.substr(0, eq), entry.substr(eq + 1));
                }
            }
        }
        return succeed(stringPairList(vars));
    )
}

HPointer systemProcessIdentityBody(HPointer /*captured*/) {
    ECO_SYSTEM_BODY_GUARD(Never,
        auto [pid, start] = currentProcessIdentity();
        HPointer startHP = alloc::allocStringFromUTF8(start);
        // ( Int, String ): slot 0 unboxed Int (0x1), slot 1 boxed String (0x0).
        // `tuple2` roots its boxed slot across allocation.
        return succeed(alloc::tuple2(alloc::unboxedInt(pid), alloc::boxed(startHP), 0x1));
    )
}

HPointer systemProcessIdentityForPidBody(uint64_t captured) {
    ECO_SYSTEM_BODY_GUARD(Never,
        int64_t pid = static_cast<int64_t>(captured);
        auto [foundPid, start] = processIdentityForPid(pid);
        HPointer startHP = alloc::allocStringFromUTF8(start);
        // ( Int, String ): slot 0 unboxed Int (0x1), slot 1 boxed String (0x0).
        // `tuple2` roots its boxed slot across allocation.
        return succeed(alloc::tuple2(alloc::unboxedInt(foundPid), alloc::boxed(startHP), 0x1));
    )
}

HPointer systemExitWithCodeBody(uint64_t captured) {
    ECO_SYSTEM_BODY_GUARD(Never,
        int code = static_cast<int>(static_cast<int64_t>(captured));
        eco_set_exit_code(code);
        auto& sched = Scheduler::instance();
        if (sched.embedMode()) {
            // The host owns the process, so only the loop stops; the host's
            // eco_app_join returns the code.
            sched.requestStop();
            return succeedUnit();
        }
        // The JIT's speculative compile threads stop before the exit runs.
        eco_run_before_exit_hook();
        std::fflush(nullptr);
        std::exit(code);
    )
}

HPointer systemSetExitCodeBody(uint64_t captured) {
    ECO_SYSTEM_BODY_GUARD(Never,
        eco_set_exit_code(static_cast<int>(static_cast<int64_t>(captured)));
        return succeedUnit();
    )
}

HPointer systemRearmEmptyEventLoopBody(HPointer /*captured*/) {
    ECO_SYSTEM_BODY_GUARD(Never,
        SystemManager::rearmEmptyEventLoop();
        return succeedUnit();
    )
}

} // namespace Eco::System
