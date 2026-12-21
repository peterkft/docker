# zephyr-sdk-1.0: Zephyr firmware for Arm Cortex-M (FRDM-MCXW72) with the
# Zephyr SDK 1.0.1, host unit tests with GoogleTest, and clang-format/tidy 20.
#
# Zephyr isn't in the image: a project fetches it with west into /src.

FROM ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391

LABEL org.opencontainers.image.title="zephyr-sdk-1.0" \
      org.opencontainers.image.description="Builds Zephyr firmware with the Zephyr SDK 1.0 (arm-zephyr-eabi), GoogleTest, clang-format and clang-tidy; for CI, runs as root"

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# Build tools, GCC 14 and LLVM 20. Versions come from the pinned Ubuntu digest.
# libclang-rt-20-dev has Clang's sanitizer runtimes; clang-20 doesn't pull it in.
# hadolint ignore=DL3008
RUN export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        ca-certificates curl file git make ninja-build cmake ccache gperf xz-utils \
        device-tree-compiler libmagic1 \
        gcc-14 g++-14 gcc-14-multilib g++-14-multilib \
        clang-20 clang-format-20 clang-tidy-20 clang-tools-20 clangd-20 llvm-20 \
        libclang-rt-20-dev \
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

# Zephyr SDK 1.0.1 with only the Arm toolchain.
ARG ZEPHYR_SDK_VERSION=1.0.1
ARG ZEPHYR_SDK_SHA256=ca9bc0ff66fafca1dac9d592a36d953cf16d096a9d09b1c0357f021cf9f6a7eb
ARG ZEPHYR_ARM_TOOLCHAIN_SHA256=21b85981cb5a1818d9bc53d82af80f208946ec038b982ff1907287572ed3a634
ENV ZEPHYR_SDK_INSTALL_DIR=/opt/zephyr-sdk-${ZEPHYR_SDK_VERSION} \
    ZEPHYR_TOOLCHAIN_VARIANT=zephyr
RUN base="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v${ZEPHYR_SDK_VERSION}"; \
    curl -fsSL -o /tmp/sdk.tar.xz "${base}/zephyr-sdk-${ZEPHYR_SDK_VERSION}_linux-x86_64_minimal.tar.xz"; \
    curl -fsSL -o /tmp/arm.tar.xz "${base}/toolchain_gnu_linux-x86_64_arm-zephyr-eabi.tar.xz"; \
    echo "${ZEPHYR_SDK_SHA256}  /tmp/sdk.tar.xz" | sha256sum -c -; \
    echo "${ZEPHYR_ARM_TOOLCHAIN_SHA256}  /tmp/arm.tar.xz" | sha256sum -c -; \
    tar -xJf /tmp/sdk.tar.xz -C /opt --no-same-owner; \
    rm -rf "${ZEPHYR_SDK_INSTALL_DIR}/hosttools"; \
    mkdir "${ZEPHYR_SDK_INSTALL_DIR}/gnu"; \
    tar -xJf /tmp/arm.tar.xz -C "${ZEPHYR_SDK_INSTALL_DIR}/gnu" --no-same-owner; \
    rm /tmp/sdk.tar.xz /tmp/arm.tar.xz; \
    test "$(cat "${ZEPHYR_SDK_INSTALL_DIR}/sdk_version")" = "${ZEPHYR_SDK_VERSION}"; \
    "${ZEPHYR_SDK_INSTALL_DIR}/gnu/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" --version | head -n 1

# GoogleTest 1.18.0, kept two ways:
#   - installed as a prebuilt lib for find_package(GTest CONFIG REQUIRED);
#   - source left at GTEST_VENDOR_DIR so a project that must build GoogleTest
#     itself (e.g. under ASan/UBSan, to keep instrumentation consistent) can do
#     so offline via FetchContent instead of fetching it over the network.
ARG GOOGLETEST_VERSION=1.18.0
ARG GOOGLETEST_SHA256=6e3191c1455468b3fc35a417fb565c1c5071aee1b7e7f85e30cf48a98d37d8b5
ENV GTEST_HOME=/opt/googletest \
    CMAKE_PREFIX_PATH=/opt/googletest \
    GTEST_VENDOR_DIR=/opt/googletest-src
RUN curl -fsSL -o /tmp/googletest.tar.gz \
        "https://github.com/google/googletest/releases/download/v${GOOGLETEST_VERSION}/googletest-${GOOGLETEST_VERSION}.tar.gz"; \
    echo "${GOOGLETEST_SHA256}  /tmp/googletest.tar.gz" | sha256sum -c -; \
    mkdir "${GTEST_VENDOR_DIR}"; \
    tar -xzf /tmp/googletest.tar.gz -C "${GTEST_VENDOR_DIR}" --strip-components=1 --no-same-owner; \
    cmake -S "${GTEST_VENDOR_DIR}" -B /tmp/googletest-build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="${GTEST_HOME}" \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON; \
    cmake --build /tmp/googletest-build; \
    cmake --install /tmp/googletest-build; \
    rm -rf /tmp/googletest-build /tmp/googletest.tar.gz; \
    test -f "${GTEST_HOME}/lib/libgtest.a"; test -f "${GTEST_HOME}/lib/libgmock_main.a"; \
    test -f "${GTEST_VENDOR_DIR}/CMakeLists.txt"

# Python tools (west, twister, pyocd, ...) in /opt/venv.
COPY requirements.txt /tmp/python/
ENV VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:$PATH
RUN python3 -m venv "${VIRTUAL_ENV}"; \
    pip install --no-cache-dir --disable-pip-version-check --no-deps \
        -r /tmp/python/requirements.txt; \
    pip check; \
    rm -rf /tmp/python

# For CI: runs as root. The checked-out source may belong to another user.
ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8
RUN git config --system --add safe.directory '*'

# Last, to keep the layers above cached.
ARG IMAGE_VERSION=dev
ENV BUILDER_IMAGE_VERSION=${IMAGE_VERSION}
LABEL org.opencontainers.image.version="${IMAGE_VERSION}"

WORKDIR /src
CMD ["bash"]
