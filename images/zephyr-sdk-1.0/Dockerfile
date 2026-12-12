# zephyr-sdk-1.0: builds Zephyr RTOS firmware for Arm Cortex-M (the NXP
# FRDM-MCXW72 first) with the Zephyr SDK 1.0.1's GCC 14.3 (arm-zephyr-eabi),
# unit-tests on the host with GoogleTest and GCC 14 or Clang 20, and checks
# code with clang-format and clang-tidy 20. C23 and C++23 work in both: on
# the target with CONFIG_STD_C23 / CONFIG_STD_CPP23, on the host with
# -std=c23 / -std=c++23.
# It keeps the image contract in the repository README: any user can run it,
# and the consumer mounts its source at /src.
#
# Zephyr itself isn't in the image: a project pins it in its west.yml and
# fetches it with west into a volume mounted on /src (the README shows how),
# so one image builds any Zephyr release that uses SDK 1.0 (Zephyr 4.4, 4.5).
#
# Every download is pinned to a version and its SHA-256; change both together.
# The Python packages are pinned, with their dependencies and hashes, in
# requirements.txt (compiled from requirements.in).

FROM ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391

LABEL org.opencontainers.image.title="zephyr-sdk-1.0" \
      org.opencontainers.image.description="Builds Zephyr firmware with the Zephyr SDK 1.0 (arm-zephyr-eabi), GoogleTest, clang-format and clang-tidy; runs as any user"

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# What Zephyr's getting-started guide installs on Ubuntu, less the GUI and
# flashing tools: device-tree-compiler stands in for the SDK's host tools
# (which only add QEMU and OpenOCD), gcc/g++ 14 with multilib build native_sim
# (32- and 64-bit) and the host unit tests in C23 and C++23, and LLVM 20 brings
# clang, clang-format, clang-tidy and clangd. libmagic1 is for python-magic.
# Package versions come from the digest-pinned Ubuntu release; pinning each one
# would break the build whenever Ubuntu ships a security update.
# hadolint ignore=DL3008
RUN export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        ca-certificates curl file git make ninja-build cmake ccache gperf xz-utils \
        device-tree-compiler libmagic1 \
        gcc-14 g++-14 gcc-14-multilib g++-14-multilib \
        clang-20 clang-format-20 clang-tidy-20 clang-tools-20 clangd-20 llvm-20 \
        python3 python3-dev python3-venv; \
    rm -rf /var/lib/apt/lists/*; \
    for tool in gcc g++ cpp gcov gcov-tool gcc-ar gcc-nm gcc-ranlib; do \
        ln -s "/usr/bin/${tool}-14" "/usr/local/bin/${tool}"; \
    done; \
    ln -s /usr/bin/gcc-14 /usr/local/bin/cc; \
    ln -s /usr/bin/g++-14 /usr/local/bin/c++; \
    for tool in clang clang++ clang-format clang-tidy clangd run-clang-tidy \
                clang-apply-replacements git-clang-format llvm-cov llvm-profdata; do \
        ln -s "/usr/bin/${tool}-20" "/usr/local/bin/${tool}"; \
    done

# Zephyr SDK 1.0.1, the minimal bundle plus only the Arm GNU toolchain (GCC
# 14.3, Binutils 2.43, newlib and picolibc), in /opt/zephyr-sdk-1.0.1.
# ZEPHYR_SDK_INSTALL_DIR points Zephyr at it, so it needs no CMake package
# registration in a home folder. Zephyr 4.5 requires SDK 1.0.1.
ARG ZEPHYR_SDK_VERSION=1.0.1
ARG ZEPHYR_SDK_SHA256=ca9bc0ff66fafca1dac9d592a36d953cf16d096a9d09b1c0357f021cf9f6a7eb
ARG ZEPHYR_SDK_ARM_SHA256=21b85981cb5a1818d9bc53d82af80f208946ec038b982ff1907287572ed3a634
ENV ZEPHYR_SDK_INSTALL_DIR=/opt/zephyr-sdk-${ZEPHYR_SDK_VERSION} \
    ZEPHYR_TOOLCHAIN_VARIANT=zephyr
RUN base="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v${ZEPHYR_SDK_VERSION}"; \
    curl -fsSL -o /tmp/sdk.tar.xz "${base}/zephyr-sdk-${ZEPHYR_SDK_VERSION}_linux-x86_64_minimal.tar.xz"; \
    echo "${ZEPHYR_SDK_SHA256}  /tmp/sdk.tar.xz" | sha256sum -c -; \
    curl -fsSL -o /tmp/arm.tar.xz "${base}/toolchain_gnu_linux-x86_64_arm-zephyr-eabi.tar.xz"; \
    echo "${ZEPHYR_SDK_ARM_SHA256}  /tmp/arm.tar.xz" | sha256sum -c -; \
    tar -xJf /tmp/sdk.tar.xz -C /opt --no-same-owner; \
    rm -rf "${ZEPHYR_SDK_INSTALL_DIR}/hosttools"; \
    mkdir "${ZEPHYR_SDK_INSTALL_DIR}/gnu"; \
    tar -xJf /tmp/arm.tar.xz -C "${ZEPHYR_SDK_INSTALL_DIR}/gnu" --no-same-owner; \
    rm /tmp/sdk.tar.xz /tmp/arm.tar.xz; \
    test "$(cat "${ZEPHYR_SDK_INSTALL_DIR}/sdk_version")" = "${ZEPHYR_SDK_VERSION}"; \
    "${ZEPHYR_SDK_INSTALL_DIR}/gnu/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" --version | head -n 1

# GoogleTest 1.18.0 (gtest, gmock and their mains), built with GCC 14 and
# installed in /opt/googletest, which is on CMAKE_PREFIX_PATH: a project's
# CMakeLists.txt finds it with find_package(GTest CONFIG REQUIRED) and links
# GTest::gtest_main or GTest::gmock_main. It's built as C++17, as GoogleTest
# requires; the tests that use it can be C++23 (both use libstdc++).
ARG GOOGLETEST_VERSION=1.18.0
ARG GOOGLETEST_SHA256=6e3191c1455468b3fc35a417fb565c1c5071aee1b7e7f85e30cf48a98d37d8b5
ENV GTEST_HOME=/opt/googletest \
    CMAKE_PREFIX_PATH=/opt/googletest
RUN curl -fsSL -o /tmp/googletest.tar.gz \
        "https://github.com/google/googletest/releases/download/v${GOOGLETEST_VERSION}/googletest-${GOOGLETEST_VERSION}.tar.gz"; \
    echo "${GOOGLETEST_SHA256}  /tmp/googletest.tar.gz" | sha256sum -c -; \
    mkdir /tmp/googletest; \
    tar -xzf /tmp/googletest.tar.gz -C /tmp/googletest --strip-components=1 --no-same-owner; \
    cmake -S /tmp/googletest -B /tmp/googletest/build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="${GTEST_HOME}" \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON; \
    cmake --build /tmp/googletest/build; \
    cmake --install /tmp/googletest/build; \
    rm -rf /tmp/googletest /tmp/googletest.tar.gz; \
    test -f "${GTEST_HOME}/lib/libgtest.a"; test -f "${GTEST_HOME}/lib/libgmock_main.a"

# The Python tools (west, Zephyr's build and test scripts, twister, pyocd,
# spsdk, gcovr, ...), in a virtual environment in /opt/venv that's first on
# PATH, writable by everyone so a project can add packages as any user. Every
# package, dependencies too, comes from requirements.txt with its hash.
COPY requirements.txt /tmp/python/
ENV VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:$PATH
RUN python3 -m venv "${VIRTUAL_ENV}"; \
    pip install --no-cache-dir --disable-pip-version-check --require-hashes --no-deps \
        -r /tmp/python/requirements.txt; \
    pip check; \
    rm -rf /tmp/python; \
    chmod -R a+w "${VIRTUAL_ENV}"

# The image contract: any UID can run the image, so the home and cache folders
# are writable by everyone. The host user owns the mounted source, so git
# trusts every folder. /etc/passwd and /etc/group are writable, for a build
# that needs a name for its UID to add one.
# /src is writable too: a project mounts a volume there for its west
# workspace (Zephyr and its modules) and its own repository below it, so a
# new volume must start writable. ccache keeps its cache in ~/.cache/ccache.
ENV HOME=/home/builder \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8
RUN mkdir -p /home/builder/.cache /home/builder/.npm /cache /src; \
    chmod 1777 /home/builder /home/builder/.cache /home/builder/.npm /cache /src; \
    chmod a+w /etc/passwd /etc/group; \
    git config --system --add safe.directory '*'

# Last, so a new version doesn't invalidate the layers above.
ARG IMAGE_VERSION=dev
ENV BUILDER_IMAGE_VERSION=${IMAGE_VERSION}
LABEL org.opencontainers.image.version="${IMAGE_VERSION}"

WORKDIR /src
CMD ["bash"]
