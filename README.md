# docker

Generic build images that projects build inside. GitHub Actions builds, smoke-tests and publishes each image to GitHub's container registry (`ghcr.io/peterkft/<image>`). A project pins an image version and pulls it from there; nothing about a project lives in this repository.

## Images

| Image | What's in it | Current version |
| --- | --- | --- |
| [`tauri-builder`](images/tauri-builder/Dockerfile) | Ubuntu 22.04, Rust (with clippy, rustfmt and the x86_64 and aarch64 musl targets), Node 24, zig with cargo-zigbuild, the Linux libraries Tauri 2 needs, and git with Git LFS, GnuPG and OpenSSH's client for testing what a project does with them. Builds Tauri apps, and static Linux binaries for x86_64 and aarch64. Linux packages built in it run on Ubuntu 22.04 and newer. | `:latest` from `main`; no version tags yet |
| [`zephyr-sdk-1.0`](images/zephyr-sdk-1.0/Dockerfile) | Ubuntu 24.04, the Zephyr SDK 1.0.1 with its Arm toolchain (`arm-zephyr-eabi`, GCC 14.3) in `$ZEPHYR_SDK_INSTALL_DIR`, GCC 14 and Clang 20 for host builds, clang-format and clang-tidy 20, GoogleTest 1.18.0 built in `$GTEST_HOME`, CMake, Ninja, ccache, dtc, and Zephyr 4.5's Python tools (west, twister, pyocd, spsdk, gcovr, …) pinned in [`requirements.in`](images/zephyr-sdk-1.0/requirements.in). Builds Zephyr firmware (any Zephyr release that uses SDK 1.0: 4.4, 4.5) for Arm Cortex-M, such as NXP's FRDM-MCXW72, in C23 and C++23, and unit-tests it on the host. Zephyr itself isn't in the image: see [Building Zephyr firmware](#building-zephyr-firmware-in-zephyr-sdk-10). Programs built for the host run on Ubuntu 24.04 and newer. | `:latest` from `main`; no version tags yet |

## Layout

```
images/
└── <image>/
    ├── Dockerfile   the image; the folder name is the image name (lower case)
    ├── smoke.sh     run inside the image, pulled from the registry, after every build
    └── ...          anything else the Dockerfile copies in (zephyr-sdk-1.0: its Python
                     requirements; requirements.in says how to recompile requirements.txt)
.github/
├── workflows/images.yml   builds, tests and publishes the images
└── dependabot.yml         monthly updates for the actions and the base images
```

## Image contract

Every image keeps these promises, so a project's build script works with any of them, except `zephyr-sdk-1.0`, which is for CI only and runs as root. Changing one is a new major version.

| What | Promise |
| --- | --- |
| User | Runs as any UID:GID given with `docker run --user`. Nothing at build time needs root. |
| Source | The project mounts it at `/src`, which is the working directory. |
| Home | `HOME=/home/builder`, writable by any user. |
| Caches a project may mount | `/home/builder/.cache` and `/home/builder/.npm`; in Rust images also `/usr/local/cargo/registry` and `/usr/local/cargo/git`. Each exists in the image and is writable by any user, so a new named volume starts with those permissions. |
| Scratch | `/cache`, writable by any user, for example for `CARGO_TARGET_DIR=/cache/target`. |
| User name | `/etc/passwd` and `/etc/group` are writable by any user, so a build that needs a name for its UID (OpenSSH's tools refuse to run without one) can add it: `getent passwd "$(id -u)" \|\| echo "builder:x:$(id -u):$(id -g)::$HOME:/bin/bash" >> /etc/passwd`. |
| Mounting volumes | Mount each volume on one of the folders above, not on a path below it. A new volume mounted on a path the image doesn't have, such as `/cache/target`, is owned by root, so a non-root user can't write to it. |
| Version | `BUILDER_IMAGE_VERSION` in the environment, plus the OCI labels `version`, `source` and `revision`. |
| Entrypoint | None. The project passes the command. |

A project typically runs:

```bash
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/src" \
  -v myproject-cargo-registry:/usr/local/cargo/registry \
  ghcr.io/peterkft/tauri-builder:latest bash scripts/build.sh
```

## Versions

- **Published tags:** every push to `main` publishes each image it built as `:latest` and `:sha-<commit>` (the first 8 characters of the commit), once its smoke test passes. Projects can follow `:latest`, or pin a `:sha-` tag to stay on one build.
- **Test tags:** every run first pushes each image it builds as `:ci-<run id>`, and the smoke test pulls that tag. The run's summary names it, so a project can try a branch's image before it's merged. Don't pin one: they're for testing and can be deleted.
- **Version tags (optional):** a git tag `<image>/vX.Y.Z` publishes `:X.Y.Z`.
  - Bump the patch version for a rebuild or a security update.
  - Bump the minor version when a toolchain version changes.
  - Bump the major version when the image contract changes.
- **Tool versions:** every download in a Dockerfile is pinned to a version and its SHA-256. Change both together.
- **What Dependabot updates:** the base image digest and the pinned actions. It doesn't move an image to a new base release, because that changes which systems the programs built in it run on; each image's `smoke.sh` checks its glibc. Toolchain versions (Rust, Node, zig, cargo-zigbuild) and base releases are changed by hand.

## Building and testing locally

```bash
docker build -t tauri-builder:dev images/tauri-builder
docker run --rm --user "$(id -u):$(id -g)" \
  -v "$PWD/images/tauri-builder/smoke.sh:/smoke.sh:ro" tauri-builder:dev bash /smoke.sh
```

A project can try a local build before it's published by pointing its image setting at `tauri-builder:dev`. For GitLane, that's `GITLANE_BUILDER_IMAGE=tauri-builder:dev`.

## Publishing

1. Push the change to a branch. The Images workflow builds the changed images and pushes each as `:ci-<run id>`. A separate job then pulls it on a fresh runner, the way a project gets it, and runs its `smoke.sh` as two different non-root users (`zephyr-sdk-1.0` as root). Watch it with `gh run watch`.
2. Merge it into `main`. That run does the same, then tags each image that passed as `:latest` and `:sha-<commit>`. The tags go on the image the smoke test pulled; nothing is rebuilt.
3. Optionally, to give a build a version, tag and push:
   ```bash
   git tag tauri-builder/v1.0.0 && git push origin tauri-builder/v1.0.0
   ```
   The tag builds and tests the image again, then publishes `:1.0.0`. Update the table above, and the projects that should pin it.

## Building Zephyr firmware in `zephyr-sdk-1.0`

The image is for CI and runs as root, so files it writes to a mounted folder belong to root. The image has the tools, not Zephyr: a project pins Zephyr in its own `west.yml` and west fetches it. A west workspace keeps Zephyr and its modules next to the project's repository, so the project mounts a named volume on `/src` for the workspace and its repository below it, at `/src/app`. The volume keeps Zephyr between runs; `/src` stays the working directory.

A `west.yml` in the project's repository that fetches only what the FRDM-MCXW72 needs:

```yaml
manifest:
  self:
    path: app            # where the repository is mounted, below /src
  remotes:
    - name: zephyrproject-rtos
      url-base: https://github.com/zephyrproject-rtos
  projects:
    - name: zephyr
      remote: zephyrproject-rtos
      revision: v4.5.0
      import:
        name-allowlist: [cmsis_6, hal_nxp]
```

```bash
run() {
  docker run --rm \
    -v myproject-west:/src -v "$PWD:/src/app" \
    -v myproject-cache:/root/.cache \
    ghcr.io/peterkft/zephyr-sdk-1.0:latest "$@"
}
run bash -c '[[ -d .west ]] || west init -l app'   # once per volume
run west update --narrow --fetch-opt=--depth=1     # after each change to west.yml
run west blobs fetch hal_nxp --auto-accept         # for Bluetooth on the MCXW72; accepts NXP's licence
run west build -b frdm_mcxw72/mcxw727c -d app/build/fw app
```

- **Board target:** in Zephyr 4.5 it's `frdm_mcxw72/mcxw727c`. The `frdm_mcxw72/mcxw727c/cpu0` older documentation shows is refused.
- **C23 and C++23 in firmware:** `CONFIG_STD_C23=y`, and `CONFIG_CPP=y` with `CONFIG_STD_CPP23=y`, in `prj.conf`. GCC 14 sets `__STDC_VERSION__` to `202000L` in C23 (Clang 20 gives `202311L`), so test for C23 with `__STDC_VERSION__ > 201710L`.
- **Flashing and debugging** aren't in the image: flash `build/zephyr/zephyr.bin` or `.hex` from the host with LinkServer or MCUXpresso. From WSL2, a container reaches the board's MCU-Link only through `usbipd`.
- **Bluetooth blobs:** the MCXW72's radio firmware comes from NXP under its own licence. `--auto-accept` accepts it, as the prompt would; read it once first (`west blobs fetch hal_nxp` in a terminal shows it). The blobs land in the volume, in `modules/hal/nxp/zephyr/blobs`, not in the image.
- **Caches:** ccache and Zephyr keep theirs in `/root/.cache`, so a volume there speeds rebuilds up.

### Unit tests with GoogleTest

Host tests build with CMake, GCC 14 (`gcc`, `g++`, the defaults) or Clang 20 (`clang`, `clang++`), and the GoogleTest in `$GTEST_HOME`, which is on `CMAKE_PREFIX_PATH`:

```cmake
set(CMAKE_C_STANDARD 23)
set(CMAKE_CXX_STANDARD 23)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)   # see clang-tidy below
find_package(GTest CONFIG REQUIRED)
target_link_libraries(my_tests PRIVATE my_lib GTest::gmock_main)
```

Build with `--coverage` under GCC for `gcovr`. Clang 20 uses GCC 14's libstdc++, and can't compile the pipe form of `std::ranges::to` (`r | std::ranges::to<std::vector>()`) with it; the call form, `std::ranges::to<std::vector>(r)`, works.

### clang-format and clang-tidy

- **clang-format:** `clang-format --dry-run --Werror` checks files against the project's `.clang-format`; `git clang-format` formats only what changed.
- **clang-tidy on host code:** `clang-tidy -p <build dir>` or `run-clang-tidy -p <build dir>`, with the project's `.clang-tidy`. With C++20 and newer, CMake 3.28 scans for C++ modules and writes GCC-only flags (`-fmodules-ts`) into `compile_commands.json`, which clang-tidy rejects: set `CMAKE_CXX_SCAN_FOR_MODULES OFF` unless the project uses modules.
- **clang-tidy on firmware code:** Zephyr's `compile_commands.json` is for `arm-zephyr-eabi-gcc`, so clang-tidy needs the Arm target, the GCC-only flags taken out, and the C++ library's and libc's headers (not GCC's own `include` folder, whose `arm_acle.h` Clang can't read):
  ```bash
  gxx="$ZEPHYR_SDK_INSTALL_DIR/gnu/arm-zephyr-eabi/bin/arm-zephyr-eabi-g++"
  mkdir -p tidy
  sed -E 's/ (-fno-reorder-functions|-mfp16-format=ieee|-fno-defer-pop|--param=min-pagesize=0|-fno-printf-return-value|-mtp=soft|-specs=picolibc.specs|-fdiagnostics-color=always)//g' \
    app/build/fw/compile_commands.json > tidy/compile_commands.json
  incs=$(echo | "$gxx" -mcpu=cortex-m33 -mthumb -xc++ -E -v - 2>&1 \
    | sed -n '/search starts here:/,/End of search/p' | grep '^ ' \
    | grep -v '/lib/gcc/arm-zephyr-eabi/[0-9.]*/include' | sed 's|^ *|--extra-arg=-isystem|')
  clang-tidy -p tidy --extra-arg-before=--target=arm-none-eabi $incs app/src/*.cpp
  ```
  Build with `-- -DCMAKE_EXPORT_COMPILE_COMMANDS=ON` if the project doesn't turn it on.

## Adding an image

Add a folder under `images/` with a `Dockerfile` that keeps the image contract, and a `smoke.sh`. The workflow picks the folder up by itself. Add the image to the table above.

## GitHub setup

- The packages are private.
- An image's first push, from any branch, creates its package, linked to this repository.
- **Cleanup:** every run adds a `:ci-<run id>` version to the package. Now and then, delete the old ones that carry no other tag: the package's page → **View and manage all versions**.
- **Give a project access:** for each project that builds in an image, open the package on github.com: your profile → **Packages** → the image → **Package settings**. Under **Manage Actions access**, add the project's repository with the role **Read**. Its workflow can then pull the image with its own `GITHUB_TOKEN`, given `packages: read`.
- **Developer login:** developers log in once with `docker login ghcr.io -u <GitHub user>`, using a personal access token (classic) with only the `read:packages` scope as the password.
