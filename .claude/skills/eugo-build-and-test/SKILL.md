---
name: eugo-build-and-test
description: Use when building, installing, or smoke-testing the Eugo triton fork wheel locally - the .eugo/eugo_pip3_install.sh env setup (EUGO_CUDA_PATH / EUGO_LLVM_PATH), the forced CMake-arg matrix (CUDA-only, proton on, apps/UT/lit off), the canonical pip3 install, the pytest smoke path, and the known failure modes (stale LLVM toolchain, MLIR_NVPTXCOMPILER_LIB, CUPTI path). Activates on "build triton", "install triton fork", "eugo_pip3_install", "smoke test triton", "run triton tests", "diagnose triton build failure", "triton wheel".
---

# Build & test the Eugo triton wheel

Drives a local `pip3 install` of the CUDA-only Eugo triton fork via `.eugo/eugo_pip3_install.sh`,
which sets the environment and forces the CMake-arg matrix so the build is reproducible and the wheel
matches upstream's layout. Use this after an upstream merge (`eugo-upstream-merge`) as the end-to-end
check. **The build depends on a prebuilt LLVM toolchain** — if upstream advanced `cmake/llvm-info.json`
past it, the build is blocked until `eugo-llvm-bump` refreshes the toolchain.

## Environment

`.eugo/eugo_pip3_install.sh` is the source of truth. It reads:

| Env var | Default | Purpose |
|---|---|---|
| `EUGO_CUDA_PATH` | `/usr/local/cuda` | CUDA root. Errors out if absent. |
| `EUGO_LLVM_PATH` | `/opt/llvm_toolchain` | Prebuilt LLVM root -> `-DLLVM_SYSPATH`. Errors out if absent. |
| `TRITON_CACHE_PATH` | `$HOME/.triton/cache` | Triton build cache (created if missing). |
| `JSON_INCLUDE_DIR` | `/usr/include` | nlohmann/json headers -> `-DJSON_INCLUDE_DIR`. |
| `EUGO_TRITON_PIP_EXTRA` | (empty) | Extra args appended to `pip3 install` (e.g. `--target /opt/foo`). |

It detects arch and prefers per-arch CUDA target dirs for CUPTI (Eugo's standard layout), falling back
to flat paths:
- `aarch64`/`arm64` -> `$EUGO_CUDA_PATH/targets/sbsa-linux`
- `x86_64` -> `$EUGO_CUDA_PATH/targets/x86_64-linux`
- else / missing -> `$EUGO_CUDA_PATH/{include,lib64}`

`CUPTI_INCLUDE_DIR` / `CUPTI_LIB_DIR` are derived from whichever exists.

## The forced CMake-arg matrix

The script exports `CMAKE_ARGS` (do not hand-edit per-run; change the script if a flag must change):

```
-DBUILD_SHARED_LIBS=ON              -DTRITON_BUILD_PYTHON_MODULE=ON
-DTRITON_CODEGEN_BACKENDS=nvidia    # CUDA-only — never add amd here
-DTRITON_BUILD_PROTON=ON            -DEUGO_TRITON_BUILD_APPS=OFF   # no bin/ CLI apps (~4x faster build)
-DTRITON_BUILD_UT=OFF               -DBUILD_TESTING=OFF            # no C++ unit tests / lit tests
-DTRITON_BUILD_WITH_CCACHE=OFF
-DLLVM_SYSPATH="$EUGO_LLVM_PATH"    -DTRITON_CACHE_PATH="$triton_cache_path"
-DCUPTI_INCLUDE_DIR=...             -DCUPTI_LIB_DIR=...
# (the old -DROCTRACER_INCLUDE_DIR=/tmp dummy was dropped post-merge: proton's ROCM FATAL_ERROR is
#  now commented out, so no AMD include dir is required — see third_party/proton/CMakeLists.txt)
-DJSON_INCLUDE_DIR="$JSON_INCLUDE_DIR"
```

Why each matters is in `.eugo/upstream_sync_plan.md` §2.5 (apps/test gating) and §2.6 (wheel layout).

## Build

```bash
# Prereqs: a CUDA install and a prebuilt LLVM toolchain at the required cmake/llvm-info.json commit.
export EUGO_CUDA_PATH=/usr/local/cuda
export EUGO_LLVM_PATH=/opt/llvm_toolchain
bash .eugo/eugo_pip3_install.sh
```

This runs `pip3 install --no-build-isolation -v "$repo_root"` — the canonical full build (codegen,
C++, and the Python wheel) via scikit-build-core. Never substitute a different build command.

> **First build after the LLVM unblock — verify proton.** The fork currently can't build (LLVM-blocked
> checkpoint). A proton AMD-neutering change (`third_party/proton/CMakeLists.txt`, see
> `.eugo/upstream_sync_plan.md` §2.4) was made while unbuilt; it is reasoned-inert but **untested**.
> On the first successful build after `eugo-llvm-bump`, confirm `libproton.so` still compiles/links.

## Test

The CUDA-only fork ships **only** the runtime wheel; `EUGO_TRITON_BUILD_APPS=OFF`, `TRITON_BUILD_UT=OFF`,
and `BUILD_TESTING=OFF` mean the `bin/` CLI apps, C++ unit tests, and lit tests are **not** built
(lit tests depend on `triton-opt`/`triton-tensor-layout` from `bin/`). What's available:

```bash
# Python unit tests (pytest; config in pytest.ini). Requires a GPU for most of python/test/unit/.
python3 -m pytest python/test/unit/test_knobs.py -v      # cheap, import-level sanity
python3 -m pytest python/test/unit/ -x                   # fuller run (needs CUDA device)
```

To temporarily re-enable the C++ unit tests for local debugging, rebuild with `TRITON_BUILD_UT=ON`.
Re-enabling the **lit** suite is more involved: the `add_lit_testsuite(...)` / `add_lit_testsuites(...)`
calls in `test/CMakeLists.txt` are **hard-commented** inside an `@EUGO_CHANGE` block (NOT gated by a
flag), so you must un-comment them AND build with `EUGO_TRITON_BUILD_APPS=ON` (which builds `bin/` and
copies FileCheck, both needed by lit). Don't commit any of these as the default. (Plan §2.5.)

## Known failure modes

| Signature | Fix |
|---|---|
| `ERROR: LLVM path not found` / build can't find MLIR/LLVM | `EUGO_LLVM_PATH` unset or wrong. Point it at the prebuilt toolchain. |
| Build succeeds against LLVM but symbols/passes mismatch, or upstream needs a newer LLVM | `cmake/llvm-info.json` advanced past `/opt/llvm_toolchain`. Rebuild the toolchain — `eugo-llvm-bump`. This is the May-4 checkpoint blocker (`dcac7c6b91`). |
| Link error: `undefined reference` / unresolved `MLIR_NVPTXCOMPILER_LIB` | Toolchain's `MLIRTargets.cmake` references an unexported absolute lib. Apply the sed fix from `eugo-llvm-bump` (Plan §3). |
| `cuda.h not found` / CUPTI headers missing | `EUGO_CUDA_PATH` wrong, or per-arch target dir absent. Verify `$EUGO_CUDA_PATH/targets/<arch>-linux/include` exists. |
| Version resolves to empty / wrong | `setup.py`'s `TRITON_VERSION = "X.Y.Z"` line changed; the pyproject regex no longer matches. See `eugo-cmake-review` + Plan §2.7. |
| Wheel missing `python/triton/**` files | `.gitignore`/install drift — add the path to `eugo_wrapper.cmake`. See `eugo-upstream-merge-reference` + Plan §2.6. |
| `ModuleNotFoundError: pytest` | `pip3 install pytest`. |

## Related

- `eugo-llvm-bump` — refresh the LLVM toolchain when `cmake/llvm-info.json` moves (the usual blocker)
- `eugo-cmake-review` — verify CMake / build-flag / `@EUGO_CHANGE` discipline before committing
- `eugo-upstream-merge` — the merge that precedes a post-sync build
- `.eugo/eugo_pip3_install.sh` — the build script this skill documents
- `.eugo/upstream_sync_plan.md` §2.5-2.7 — why apps/tests are off and how the wheel is shaped
