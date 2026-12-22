# ⚙️ C++23 for Native Binaries

C++ is **the exception**, not the hot-path default — that is [Rust](rust-apis.md). Pick C++ for a reason in the table, then pay for it: strict warnings, two compilers, sanitizers that are proven to fire.

Numbers: one shipped C++23 CLI, ~97k lines, `As of 2026-12`, on a shared 8-core box. Compare them with each other, not with yours.

## 🎯 When to reach for it

| Reach for C++23 when | Otherwise |
|---|---|
| the SDKs you must link are C or C++ (engines, platform, media, drivers) | Rust for a new network service |
| you need control of memory layout and allocators | Rust |
| one static file that starts in single-digit ms is the product | Bun, when 50 ms of startup is fine |
| the codebase is already C++ | keep it; do not rewrite |
| the job is glue: orchestrating builds, calling APIs | **Bun, always** — every C++ edit costs a rebuild |

Parsing hostile bytes in C++ is part of the threat model: `std::span<const std::byte>` plus a bounds-checked reader, a fuzz target in the same PR, never `reinterpret_cast` onto a struct.

## 🧱 Toolchain

| Piece | Choice | Because |
|---|---|---|
| Compilers | GCC 14+ **and** Clang 19+, both in CI | GCC 13 lacks `<print>`; Clang 18 cannot use `std::expected` with newer libstdc++; code clean on one fails on the other |
| Build | CMake 3.28+ presets + Ninja | one name per lane: `cmake --preset asan` |
| Packages | vcpkg manifest, `builtin-baseline` pinned | binary cache; OpenSSL has no CMake build. A few leaf libraries: `FetchContent` pinned to a 40-hex commit |
| Linker, dev builds | mold, else lld | link time is paid on every edit |
| Compile cache | ccache through `CMAKE_CXX_COMPILER_LAUNCHER` | cold CI 47 min, warm under 4 |
| Tests | Catch2 v3 through CTest, tags select | |
| Format, lint | clang-format · clang-tidy, one pinned LLVM major | tidy 22 flags code tidy 19 passes |
| Modules | **no** — `CMAKE_CXX_SCAN_FOR_MODULES OFF` | the scan slows every build; compiled interfaces are per-compiler |
| Precompiled headers | **no** | measured slower: cold 230 s with, 162 s without; warm 38 s vs 11 s |

## 🚦 Flags

```cmake
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)

# own targets only, never dependencies
target_compile_options(app_options INTERFACE
  -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Wsign-conversion
  -Wnon-virtual-dtor -Wold-style-cast -Wcast-align -Woverloaded-virtual
  -Wnull-dereference -Wdouble-promotion -Wimplicit-fallthrough -fno-omit-frame-pointer
  "$<$<CXX_COMPILER_ID:GNU>:-Wduplicated-cond;-Wlogical-op>"
  $<$<BOOL:${APP_WERROR}>:-Werror>)

if(APP_SANITIZE)   # "address,undefined" or "thread"
  target_compile_options(app_options INTERFACE -fsanitize=${APP_SANITIZE} -fno-sanitize-recover=all)
  target_link_options(app_options INTERFACE -fsanitize=${APP_SANITIZE})
  target_compile_definitions(app_options INTERFACE _GLIBCXX_ASSERTIONS)
endif()
```

| Preset | Settings |
|---|---|
| `debug` | `Debug`, mold, split DWARF |
| `asan` | `RelWithDebInfo`, `-O2 -g1`, `address,undefined`, `-Werror` |
| `tsan` | same, `thread`; its own build directory |
| `release` | `-O2 -DNDEBUG`, `CMAKE_INTERPROCEDURAL_OPTIMIZATION ON` |
| `dist` | `release` + fully static musl, tests off |

Never `-ffast-math` or `-march=native`: refuse both at configure time.

## 🧪 Sanitizers — prove they fire

**A sanitizer lane that never went red proves nothing.** Plant one bug per sanitizer in a canary test and require the report.

| Trap | Fix |
|---|---|
| UBSan prints and carries on, so the test passes | `-fno-sanitize-recover=all` |
| a test label nothing carries selects zero tests, green | `ctest --no-tests=error` |
| assertions were Debug-only and CI built no Debug | `_GLIBCXX_ASSERTIONS` in the sanitizer builds |
| dropping ASan to `-O1` is 15–36% cheaper | keep `-O2`: GCC's flow warnings need it, and one caught a real bug |
| frames read `<null>`, suppressions never match | install `llvm-symbolizer` |
| TSan dies at startup on some runners | `sysctl vm.mmap_rnd_bits=28` |
| ASan misses an overflow inside a stack-backed arena | back arenas with heap memory in sanitizer tests |

Slow suite under ASan → run it on Clang first: 464 s against GCC's 815 s for the same end-to-end tests.

## ✍️ Language rules

| Area | Rule |
|---|---|
| Ownership | every fd, process, temp file and transaction has an owning object. No bare `close()`, `free()`, `delete` in business code → [resource lifetimes](../architecture/resource-lifetimes.md) |
| Pointers | value first, then `unique_ptr`; `shared_ptr` needs a one-line reason |
| Classes | rule of zero; otherwise define or delete all five |
| Errors | `[[nodiscard]] std::expected<T, Error>`; `Error` is `{code, message, fix}` → [errors are instructions](../architecture/errors-as-instructions.md). Exceptions are caught at the boundary, never swallowed |
| Enums | `switch` without `default:` — a new value fails to compile |
| Views | take `string_view` and `span` as parameters; never store one past its owner, or a reference into a growing vector |
| Threads | message passing first; else one mutex per invariant, never held across I/O or a callback. No raw `std::thread`: an owned `std::jthread`, declared last so it joins first |
| Coroutines | no capturing-lambda coroutines; no lock and no container pointer held across `co_await` |
| Fork | allocate nothing between `fork` and `exec` in a threaded process |
| Startup | no static constructor that does work, no `<iostream>` |
| Tests | no network, no sleep, a fake clock; new shared state gets a test on real threads under TSan |

## 🏎️ Keep the loop short

| Lever | Measured |
|---|---|
| thin archives (`ar --thin`) | archive step 6.7 s → 0.1 s, on a 16.8 s edit-to-relinked loop |
| `TMPDIR` on tmpfs | ten disk-bound tests 137 s → 88 s |
| cache clang-tidy results by file content | one file 48.9 s uncached; 1.5 s on a hit |
| shard clang-tidy | 4 jobs: it costs about 9× the compile of the same file |
| one `vcpkg_installed` for every worktree | 40 s and 1 GB saved per tree |
| split the coroutine-heavy file | one file was 64 s of a 74 s header rebuild |

## 📦 Ship one static binary

- Build inside Alpine against **musl**. Static glibc breaks in `getaddrinfo` and `getpwuid`.
- `-ffunction-sections -fdata-sections -Wl,--gc-sections`, for dependencies too.
- Keep symbols before stripping: `objcopy --only-keep-debug`, then `strip`.
- Budget size, startup and idle memory in a committed file; CI fails past it → [perf gates](../developer-experience/perf-regression-gates.md). Reached here: 17.4 MiB, 4.4 ms, 14.3 MiB.
- Static OpenSSL carries CA paths the user's machine may not have: probe the known bundle paths.
- **Measure the allocator, never assume it.** mimalloc won an 8-thread synthetic 2.8 s to 16 s, and lost in the real app on startup (4.2–6.4 ms vs 2.7) and idle memory.

---

**Related:** [rust-apis.md](rust-apis.md) · [../developer-experience/smart-builds.md](../developer-experience/smart-builds.md) · [../architecture/memory-and-leaks.md](../architecture/memory-and-leaks.md)
