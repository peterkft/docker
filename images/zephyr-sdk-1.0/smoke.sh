#!/usr/bin/env bash
# Smoke test for the zephyr-sdk-1.0 image. The Images workflow pulls the image
# it just pushed and runs this inside it as non-root users: the runner's own
# UID and an arbitrary one.
#   docker run --rm --user "$(id -u):$(id -g)" \
#     -v "$PWD/images/zephyr-sdk-1.0/smoke.sh:/smoke.sh:ro" zephyr-sdk-1.0:dev bash /smoke.sh
# It fetches Zephyr (only what the FRDM-MCXW72 needs, shallow) from GitHub.
set -euo pipefail

# The Zephyr release the firmware test builds, and the board it builds for.
ZEPHYR_VERSION=v4.5.0
BOARD=frdm_mcxw72/mcxw727c

echo "zephyr-sdk-1.0 ${BUILDER_IMAGE_VERSION:-unknown}, running as $(id -u):$(id -g)"

# A build that needs a name for its UID adds it, as the image contract says.
if ! getent passwd "$(id -u)" >/dev/null; then
  echo "builder:x:$(id -u):$(id -g)::$HOME:/bin/bash" >> /etc/passwd
fi
if ! getent group "$(id -g)" >/dev/null; then
  echo "builder:x:$(id -g):" >> /etc/group
fi
getent passwd "$(id -u)"

# Programs built here for the host (unit tests, tools) need this glibc or
# newer. Change this only on purpose.
glibc="$(getconf GNU_LIBC_VERSION)"
echo "$glibc"
if [[ "$glibc" != "glibc 2.39" ]]; then
  echo "Expected glibc 2.39 (Ubuntu 24.04), found $glibc" >&2
  exit 1
fi

# Home, caches, scratch and the west workspace must be writable by whoever
# runs the image.
for dir in "$HOME" "$HOME/.cache" "$HOME/.npm" /cache /src /opt/venv/lib/python3.12/site-packages; do
  touch "$dir/.smoke-$$"
  rm "$dir/.smoke-$$"
done

# The tool versions this image promises.
[[ "$(gcc -dumpfullversion)" == 14.* ]]
[[ "$(c++ -dumpfullversion)" == 14.* ]]
[[ "$(clang --version)" == *"clang version 20."* ]]
[[ "$(clang-format --version)" == *"clang-format version 20."* ]]
[[ "$(clang-tidy --version)" == *"LLVM version 20."* ]]
[[ "$(python --version)" == "Python 3.12."* ]]
[[ "$(command -v python)" == /opt/venv/bin/python ]]
gcc --version | head -n 1
clang --version | head -n 1
clang-format --version
clang-tidy --version | grep -m1 'LLVM version'
cmake --version | head -n 1
echo "ninja $(ninja --version)"
dtc --version
ccache --version | head -n 1
west --version
python --version
pip check
gcovr --version | head -n 1
twister_deps="$(python -c 'import pykwalify, yaml, elftools, junitparser, psutil, ply, spsdk; print("ok")')"
[[ "$twister_deps" == ok ]]

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

# The Zephyr SDK's Arm toolchain: GCC 14.3, and C23 and C++23 code for the
# MCXW72's Cortex-M33 compiled with it.
echo "ZEPHYR_SDK_INSTALL_DIR=$ZEPHYR_SDK_INSTALL_DIR"
[[ "$(cat "$ZEPHYR_SDK_INSTALL_DIR/sdk_version")" == 1.0.1 ]]
arm_gcc="$ZEPHYR_SDK_INSTALL_DIR/gnu/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc"
"$arm_gcc" --version | head -n 1
[[ "$("$arm_gcc" -dumpversion)" == 14.3.* ]]
cat > target.c <<'EOF'
#include <stdint.h>
constexpr uint32_t kMagic = 0xC23u;
static_assert(kMagic == 0xC23u);
[[nodiscard]] uint32_t magic(const uint32_t *p) { return p == nullptr ? kMagic : *p; }
EOF
cat > target.cpp <<'EOF'
#include <array>
#include <cstdint>
#include <utility>
consteval std::uint32_t sum(auto... v) { return (0u + ... + v); }
[[nodiscard]] std::uint32_t pick(bool b) {
    if consteval { return 0; }
    std::array<std::uint32_t, 3> a{1, 2, 3};
    return b ? a[2] : std::to_underlying(static_cast<std::byte>(sum(1u, 2u)));
}
static_assert(__cplusplus >= 202302L);
EOF
"$arm_gcc" -mcpu=cortex-m33 -mthumb -std=c23 -Wall -Wextra -Werror -c target.c -o target_c.o
"${arm_gcc%gcc}g++" -mcpu=cortex-m33 -mthumb -std=c++23 -fno-exceptions -fno-rtti \
  -Wall -Wextra -Werror -c target.cpp -o target_cpp.o
info="$(file -b target_cpp.o)"
echo "target_cpp.o: $info"
[[ "$info" == *"ELF 32-bit LSB relocatable, ARM"* ]]

# Host unit tests: a C23 and C++23 library tested with GoogleTest, built and
# run with GCC (with gcovr coverage) and with Clang, the way a project's
# CMakeLists.txt would.
mkdir -p host/src host/tests
cat > host/CMakeLists.txt <<'EOF'
cmake_minimum_required(VERSION 3.28)
project(smoke LANGUAGES C CXX)
set(CMAKE_C_STANDARD 23)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
# With C++20 and newer, CMake scans for modules and gives GCC flags
# (-fmodules-ts, -fdeps-format) that clang-tidy rejects: off unless needed.
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)
find_package(GTest CONFIG REQUIRED)
enable_testing()
add_library(ring src/ring.c src/parse.cpp)
target_include_directories(ring PUBLIC src)
target_compile_options(ring PRIVATE -Wall -Wextra -Werror)
add_executable(ring_tests tests/ring_tests.cpp)
target_link_libraries(ring_tests PRIVATE ring GTest::gmock_main)
include(GoogleTest)
gtest_discover_tests(ring_tests)
EOF
cat > host/src/ring.h <<'EOF'
#pragma once
#ifdef __cplusplus
#include <cstdint>
#include <expected>
#include <string_view>
extern "C" {
#else
#include <stdint.h>
#endif
uint32_t ring_next(uint32_t index, uint32_t size);
#ifdef __cplusplus
}
enum class ParseError { kEmpty, kNotANumber };
std::expected<int, ParseError> parse_int(std::string_view text);
#endif
EOF
cat > host/src/ring.c <<'EOF'
#include "ring.h"
constexpr uint32_t kFirst = 0;
uint32_t ring_next(uint32_t index, uint32_t size) {
    typeof(index) next = index + 1;
    return next == size ? kFirst : next;
}
EOF
cat > host/src/parse.cpp <<'EOF'
#include <charconv>

#include "ring.h"
std::expected<int, ParseError> parse_int(std::string_view text) {
    if (text.empty()) {
        return std::unexpected(ParseError::kEmpty);
    }
    int value = 0;
    auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), value);
    if (error != std::errc{} || end != text.data() + text.size()) {
        return std::unexpected(ParseError::kNotANumber);
    }
    return value;
}
EOF
cat > host/tests/ring_tests.cpp <<'EOF'
#include "ring.h"
#include <gmock/gmock.h>
#include <gtest/gtest.h>
#include <print>
#include <ranges>
#include <vector>
TEST(Ring, Wraps) {
    EXPECT_EQ(ring_next(0, 3), 1u);
    EXPECT_EQ(ring_next(2, 3), 0u);
}
TEST(Parse, Expected) {
    EXPECT_EQ(parse_int("42"), 42);
    EXPECT_EQ(parse_int("").error(), ParseError::kEmpty);
    EXPECT_EQ(parse_int("4x").error(), ParseError::kNotANumber);
}
TEST(Cpp23, Ranges) {
    // Clang 20 can't compile the pipe form, iota(1, 4) | ranges::to<vector>(),
    // with Ubuntu 24.04's libstdc++ 14.2 (std::forward_like); the call works.
    auto v = std::ranges::to<std::vector>(std::views::iota(1, 4));
    EXPECT_THAT(v, ::testing::ElementsAre(1, 2, 3));
    std::println("C++ {}", __cplusplus);
}
EOF
for compiler in gcc clang; do
  cxx="g++"; flags="--coverage"
  if [[ "$compiler" == clang ]]; then cxx="clang++"; flags=""; fi
  cmake -S host -B "build-$compiler" -G Ninja -DCMAKE_C_COMPILER="$compiler" -DCMAKE_CXX_COMPILER="$cxx" \
    -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" >/dev/null
  cmake --build "build-$compiler"
  ctest --test-dir "build-$compiler" --output-on-failure
done
gcovr --root host --object-directory build-gcc --filter host/src --fail-under-line 100

# clang-format: a project's .clang-format, a file that follows it and one
# that doesn't.
cat > host/.clang-format <<'EOF'
BasedOnStyle: Google
IndentWidth: 4
ColumnLimit: 100
EOF
clang-format --dry-run --Werror host/src/parse.cpp
printf 'int  f( int x ){return x;}\n' > host/src/ugly.cpp
if clang-format --dry-run --Werror host/src/ugly.cpp 2>/dev/null; then
  echo "clang-format didn't flag a badly formatted file" >&2
  exit 1
fi
rm host/src/ugly.cpp

# clang-tidy: runs on the GCC build's compile_commands.json, finds nothing in
# clean code and finds what it should in code that isn't.
cat > host/.clang-tidy <<'EOF'
Checks: "-*,bugprone-*,-bugprone-easily-swappable-parameters,modernize-*,-modernize-use-trailing-return-type,performance-*,readability-braces-around-statements"
WarningsAsErrors: "*"
EOF
clang-tidy -p build-gcc --quiet host/src/parse.cpp
cat > host/src/legacy.cpp <<'EOF'
int *find(int *p) { if (p == 0) return 0; return p; }
EOF
if clang-tidy --quiet host/src/legacy.cpp -- -std=c++23 2>/dev/null; then
  echo "clang-tidy didn't flag code it should have" >&2
  exit 1
fi
run-clang-tidy -p build-gcc -quiet 'host/src/.*\.(c|cpp)$' >/dev/null

# Zephyr: a west workspace with Zephyr pinned and only the modules the
# FRDM-MCXW72 needs, then a C23 and C++23 application built for it with the
# SDK. A project does the same with a volume on /src (see the README).
mkdir -p zws/app/src
cat > zws/app/west.yml <<EOF
manifest:
  self:
    path: app
  remotes:
    - name: zephyrproject-rtos
      url-base: https://github.com/zephyrproject-rtos
  projects:
    - name: zephyr
      remote: zephyrproject-rtos
      revision: ${ZEPHYR_VERSION}
      import:
        name-allowlist: [cmsis_6, hal_nxp]
EOF
cat > zws/app/CMakeLists.txt <<'EOF'
cmake_minimum_required(VERSION 3.20.0)
find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(smoke LANGUAGES C CXX)
target_sources(app PRIVATE src/main.cpp src/version.c)
EOF
cat > zws/app/prj.conf <<'EOF'
CONFIG_CPP=y
CONFIG_STD_CPP23=y
CONFIG_STD_C23=y
CONFIG_REQUIRES_FULL_LIBCPP=y
CONFIG_PRINTK=y
EOF
cat > zws/app/src/version.c <<'EOF'
#include <stdint.h>
constexpr uint32_t kVersion = 2023;
// C23, as GCC 14 reports it: 202000L (Clang 20 and GCC 15 give 202311L).
static_assert(__STDC_VERSION__ > 201710L);
uint32_t app_version(void) { return kVersion; }
EOF
cat > zws/app/src/main.cpp <<'EOF'
#include <zephyr/kernel.h>
#include <zephyr/sys/printk.h>
#include <array>
#include <cstdint>
#include <utility>
static_assert(__cplusplus >= 202302L);
extern "C" std::uint32_t app_version(void);
enum class Led : std::uint8_t { kRed = 1, kGreen = 2 };
int main() {
    constexpr std::array leds{Led::kRed, Led::kGreen};
    for (auto led : leds) {
        printk("led %u, C %u\n", std::to_underlying(led), app_version());
    }
    return 0;
}
EOF
(
  cd zws
  west init -l app
  west update --narrow --fetch-opt=--depth=1
  west build -b "$BOARD" -d build app -- -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
)
grep -q '^CONFIG_STD_CPP23=y' zws/build/zephyr/.config
grep -q '^CONFIG_STD_C23=y' zws/build/zephyr/.config
info="$(file -b zws/build/zephyr/zephyr.elf)"
echo "zephyr.elf: $info"
[[ "$info" == *"ELF 32-bit LSB executable, ARM"* ]]
"$ZEPHYR_SDK_INSTALL_DIR/gnu/arm-zephyr-eabi/bin/arm-zephyr-eabi-size" zws/build/zephyr/zephyr.elf
test -s zws/build/zephyr/zephyr.bin

echo "Smoke test passed"
