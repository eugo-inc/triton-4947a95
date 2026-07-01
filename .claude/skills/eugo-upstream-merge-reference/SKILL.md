---
name: eugo-upstream-merge-reference
description: Use when you need the deep per-file conflict resolutions for an Eugo triton upstream merge - the reference companion to eugo-upstream-merge holding the recurring-conflict taxonomy for the CUDA-only fork and a per-file resolution table that points into .eugo/upstream_sync_plan.md by section. Covers reverse-conflicts on our build flags, AMD/ROCm marker re-introductions, proton HIP gating, the EUGO_TRITON_BUILD_APPS/test gating, the eugo_wrapper.cmake wheel layout, the dynamic version regex, the setup.py rename-vs-version nuance, the .gitignore mess, and wheel-parity checks. Activates on "per-file conflict resolution", "reverse-conflict", "AMD re-introduced", "proton HIP", "wheel parity", "gitignore mess", "conflict catalog", "how did we resolve <file> last time".
---

# Upstream merge reference (deep companion)

Deep companion to `eugo-upstream-merge` (read that first for the workflow). This is the per-topic
lookup. **It does not restate the catalog** — the file-by-file detail lives once in
`.eugo/upstream_sync_plan.md` §2, and the rows below point into it by section. That single-source rule
is deliberate: two copies of the catalog drift (exactly the failure that left `CLAUDE.md §4` stale).

## Recurring conflict categories (the why)

Classify each conflict up front and the resolution shape is decided before you read the hunk:

1. **Reverse-conflicts on our build flags** — upstream re-introduces exactly what we removed
   (`-Werror`, `-fno-exceptions`/`-fno-rtti` via `TRITON_DISABLE_EH_RTTI_FLAGS`, `-fvisibility=hidden`).
   A naive 3-way merge can silently re-accept the upstream form with **no conflict marker**. Keep ALL
   four Eugo overrides; verify each by hand (`sync_audit.sh` asserts them). Plan §2.1.
2. **AMD/ROCm marker re-introduction** — upstream adds a new `MLIR*AMDGPU*`/`MLIR*ROCDL*`/`LLVMAMDGPU*`
   entry to `TRITON_LIBRARIES` or a sibling link list. Comment it out + tag. Plan §2.2.
3. **Proton HIP/ROCtracer additions** — upstream (which actively develops proton) adds a new
   HIP/HSA/ROCtracer include, source file, or `__HIP_PLATFORM_AMD__` define. Re-neuter with a fresh
   `@begin/@end` block. Plan §2.4.
4. **`third_party/amd/**` growth** — new files/dirs arrive; keep them off the build (no
   `add_subdirectory`, no dialect registration). Plan §2.3.
5. **Install-layout / `.gitignore` drift** — upstream reshuffles what's tracked or where things
   install; `eugo_wrapper.cmake` re-asserts the wheel layout. Plan §2.6, §3.
6. **Option-flip no-ops** — upstream flips a default dead in our build; take theirs for free
   convergence (the install script forces the values we care about). Plan §1.4.

**Convergence over divergence.** Every `@EUGO_CHANGE` is recurring merge-conflict debt; carry a
divergence only with a concrete, currently-active reason. When upstream RESTRUCTURES a file we
annotated, follow it rather than pinning to the old shape.

## Per-file resolution table (points into `.eugo/upstream_sync_plan.md`)

| File / area | Conflict kind | Resolution rule | Plan § |
|---|---|---|---|
| `CMakeLists.txt` build-flag block (~L280-308) | reverse-conflict (the four non-negotiables) | Keep all four: `TRITON_DISABLE_EH_RTTI_FLAGS ""`, no active `-fvisibility=hidden`, `-Wno-error`+`-Wno-covered-switch-default`, `TRITON_EXT_ENABLED` OFF. Never accept upstream's re-added flags. | §2.1 |
| `CMakeLists.txt` `TRITON_LIBRARIES` | AMD-marker re-introduction | Comment out any new AMD/ROCm lib + tag `- no AMD support`. | §2.2 |
| `lib/Conversion/TritonGPUToLLVM/CMakeLists.txt`, `lib/Target/LLVMIR/CMakeLists.txt` | AMD-marker re-introduction | Keep `MLIRGPUToROCDLTransforms` / `MLIRROCDLToLLVMIRTranslation` commented. | §2.2 |
| `third_party/amd/**` | new AMD files wired to build | Leave on disk; never `add_subdirectory` / register. Block-comment new CMake. | §2.3 |
| `third_party/proton/**` | HIP/ROCtracer additions | Re-neuter new HIP/HSA/ROCtracer includes, files, and `__HIP_PLATFORM_AMD__`. | §2.4 |
| `CMakeLists.txt` app/FileCheck gating, `test/CMakeLists.txt`, `test/lib/CMakeLists.txt` | test/app re-enable | Keep `EUGO_TRITON_BUILD_APPS` gating; keep lit tests commented; keep `test/` `add_subdirectory` (ships `libGPUInstrumentationTestLib.so`) but Analysis/Dialect gated. | §2.5 |
| `eugo_wrapper.cmake` + `pyproject.toml [tool.scikit-build.wheel]` | install-layout / gitignore drift | `eugo_wrapper.cmake` is Eugo-only (no conflict) but MUST stay `include()`-d last; add newly-dropped paths to its `install(DIRECTORY ...)`. Keep the `triton/_C/include/**` wheel exclude. | §2.6 |
| `pyproject.toml` version + `setup.py` | static-vs-dynamic version | Keep `dynamic = ["version"]` + the scikit-build-core regex on `setup.py`. Keep `setup.py` present (regex reads it) but never let pip run it as a build script. | §2.7 |
| `bin/__eugo_version_for_posterity_*` | — | Keep-ours; never delete on a merge. | §2.8 |

## Two nuances that bite

- **`setup.py`: present, not executed.** Our `pyproject.toml` routes the build through
  scikit-build-core / CMake so pip never runs `setup.py` as a build script — but scikit-build-core
  still **reads** `setup.py` for the version regex (`^TRITON_VERSION = "[0-9.]+"`). So `setup.py`
  must stay present and matchable. Deleting/renaming it breaks the version; leaving it "active" as a
  build script causes the trouble `__info.md` warns about. Both constraints hold at once. Plan §2.7, §3.
- **The `.gitignore` mess.** The forked-from baseline had `*.py` files present on GitHub but untracked
  by git (`python/triton/backends/{__init__,compiler,driver}.py`, `language/extra/{__init__,libdevice}.py`,
  …). `eugo_wrapper.cmake`'s `install(DIRECTORY ... FILES_MATCHING PATTERN "*.py")` covers these by
  pattern, so a fresh sync should not need manual re-adds — **but verify the wheel contents** anyway.

## Wheel parity check (after a successful build)

Confirm our wheel matches upstream's PyPI wheel (Plan §3):
```bash
# Unpack the matching PyPI manylinux x86_64 wheel and ours; compare file lists.
find . ! -path "*__pycache__*"     # run in each unpacked wheel root, diff the two
```
Ours may legitimately **lack** AMD content (`language/extra/hip/`, `backends/amd/`) and vendored
NVIDIA `bin`/`include`/`lib` (system-provided) — but must not lack anything else and must not add
extras. `libdevice.10.bc` is the one vendored NVIDIA file we intentionally ship.

## Known failure modes

| Signature | Fix |
|---|---|
| A build flag we removed is back (`-Werror`, `-fno-rtti`, `-fvisibility=hidden`) after a "clean" merge | Reverse-conflict silently re-accepted upstream. Restore the Eugo override; `sync_audit.sh` build-flag check catches it. Plan §2.1. |
| New `MLIR*AMDGPU*` / `LLVMAMDGPU*` link entry compiles AMD in | Comment out + `@EUGO_CHANGE - no AMD support`. Plan §2.2. |
| Proton fails to build referencing HIP/ROCtracer | Upstream added a HIP path; re-neuter it. Plan §2.4. |
| Wheel is missing `python/triton/**` files present on PyPI | `.gitignore`/install drift — add the path to `eugo_wrapper.cmake` `install(DIRECTORY ...)`. Plan §2.6. |
| `MLIR_NVPTXCOMPILER_LIB` unresolved at link | LLVM-toolchain-side fix — `eugo-llvm-bump`. Plan §3. |

## Related

- `eugo-upstream-merge` — the workflow + ownership + verification quick-guide (start there)
- `.eugo/upstream_sync_plan.md` — the single deep per-file catalog this skill navigates
- `eugo-cmake-review` — BUILD-safety / CMake parity review after the merge
- `eugo-build-and-test` — the post-merge build + smoke-test gate
- `eugo-llvm-bump` — the `cmake/llvm-info.json` bump + toolchain rebuild
