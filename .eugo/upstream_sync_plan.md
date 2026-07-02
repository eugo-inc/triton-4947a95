<!-- @EUGO_CHANGE -->
# Upstream Sync Plan — Eugo Triton Fork

> **What this is.** The durable, repo-resident catalog for merging upstream
> `triton-lang/triton:main` into the `eugo-inc/triton-4947a95` fork. It is the **single deep
> source of per-file detail** for the sync. It pairs with:
> - [`CLAUDE.md`](../CLAUDE.md) — the always-loaded high-level merge convention + policy.
> - [`.eugo/sync_audit.sh`](sync_audit.sh) — the automated read-only audit that gates a sync.
> - [`.eugo/eugo_change_snapshot.txt`](eugo_change_snapshot.txt) — frozen per-file `@EUGO_CHANGE`
>   counts the audit checks against.
> - The `.claude/skills/eugo-*` suite — trigger-activated operator guides that **cite this file's
>   section numbers** (`eugo-upstream-merge`, `eugo-upstream-merge-reference`, `eugo-cmake-review`,
>   `eugo-build-and-test`, `eugo-llvm-bump`).
>
> **What this is for.** Every upstream sync follows §1 (stable) and resolves against the §2 catalog
> (refreshed per sync). §3 is the recurring-gotcha checklist. The upstream origin of much of §2 is
> protomolecule's `dependencies/python/wave_4/triton/__info.md` "Possible Conflicts" — distilled
> here so the triton repo is self-contained.
>
> **Do not duplicate this catalog.** The skills navigate and cite it; they must not restate the
> per-file resolutions. One catalog, many pointers.

---

## §1. Strategy (stable across syncs)

### 1.1 Branch strategy
- `eugo-main` is the fork's long-lived tracking branch (upstream is `triton-lang/triton:main`). All
  sync work happens on a **dated branch off `eugo-main`**, never on `eugo-main` directly. Naming:
  `<initials>/feat/<MM-DD-YY>-merge-upstream` (e.g., `bwl1289/feat/05-04-26-merge-upstream`, the
  May-4 merge that produced PRs #1/#2).
- The branch carries the merge commit, all conflict resolutions, and the snapshot refresh as one
  reviewable PR. `eugo-main` is fast-forwarded only after review.

### 1.2 Merge, never rebase
- Use `git merge upstream/main`. **Never `git rebase`, never `--squash`.** The default `--no-ff`
  merge commit is load-bearing: it preserves upstream history and lets `git log --first-parent`
  show the Eugo-side timeline cleanly. Rebasing re-conflicts every Eugo commit against upstream
  churn; one merge collapses it to a single pass.

### 1.3 Remotes & unshallow
```bash
git remote -v            # origin = eugo-inc/triton-4947a95, upstream = triton-lang/triton
git remote add upstream https://github.com/triton-lang/triton.git 2>/dev/null || true
git rev-parse --is-shallow-repository   # if true:
git fetch upstream --unshallow          # merge needs full history to find the merge base
```
`upstream` is already configured in this checkout.

### 1.4 Resolution order (highest-risk first)
Resolve while attention is freshest, hardest first. For triton the risk ranking is:
1. **`CMakeLists.txt` (root)** — the build-flag block (§2.1) + AMD `TRITON_LIBRARIES` (§2.2) +
   `EUGO_TRITON_BUILD_APPS`/app-gating (§2.5) + the `eugo_wrapper.cmake` include. Densest file.
2. **`pyproject.toml`** (§2.6/§2.7) — a live conflict zone (PEP 621 static-vs-dynamic version,
   scikit-build-core sections). Pair-resolve.
3. **`third_party/proton/**`** (§2.4) — upstream actively develops proton; HIP/ROCtracer bits must
   be re-neutered.
4. **`third_party/amd/**`, `lib/Conversion/**`, `lib/Target/**`** (§2.2/§2.3) — AMD disabling.
5. **`test/**`** (§2.5) — app/lit-test gating.
6. Everything else — usually clean take-theirs (pure upstream churn with no `@EUGO_CHANGE`).

Scan fast for `@EUGO_CHANGE` markers; batch take-theirs the rest. **Convergence over divergence:**
every `@EUGO_CHANGE` is recurring merge-conflict debt — if upstream now does the same thing
natively, drop our marker (with intent, noted in the merge commit).

### 1.5 The audit + snapshot pairing
- `./.eugo/sync_audit.sh` — read-only; **must exit 0** before the PR. Checks `@begin`/`@end`
  balance, annotation-count drift vs the snapshot, the CUDA-only invariant, the four build-flag
  overrides, legacy markers, file presence, and version-regex sanity. See `eugo-cmake-review`.
- `./.eugo/sync_audit.sh snapshot` — regenerates `.eugo/eugo_change_snapshot.txt` when you have
  **intentionally** changed an `@EUGO_CHANGE` count. Commit the refreshed snapshot in the same
  commit as the count change.

### 1.6 Never stage without approval
Leave resolved files modified-but-unstaged and report. `git checkout --ours/--theirs`, Edit, Write
are fine (they don't touch the index). **Do not `git add`/`commit`/`push`** without the maintainer's
explicit go-ahead.

---

## §2. Per-file `@EUGO_CHANGE` catalog

Inventory (approximate historical baseline — the **live** per-file counts are in
[`.eugo/eugo_change_snapshot.txt`](eugo_change_snapshot.txt), which the audit checks; this figure is
not kept in lockstep): roughly ~25 tracked upstream files carry `@EUGO_CHANGE` markers (~125
occurrences; the snapshot has exact per-file counts — the audit reports "25 files"). The 3
wholly-Eugo-owned marker-bearing files (`CLAUDE.md`, `eugo_wrapper.cmake`, `.eugo/eugo_pip3_install.sh`)
are counted separately, not under "upstream" (§2.9). Default for
any file carrying `@EUGO_CHANGE`: **keep ours; let upstream's structural churn flow only where it
doesn't collide with a marker.** Never blanket accept-theirs on a marked file.

### 2.1 Build-flag policy — `CMakeLists.txt` (~L280-308) — THE FOUR NON-NEGOTIABLES
Inside `if(NOT MSVC)` under `# Disable warnings that show up in external code`. The maintainer has
been explicit these are non-negotiable (memory `feedback_build_flags`).

1. **Exceptions + RTTI propagate.** `set(TRITON_DISABLE_EH_RTTI_FLAGS "")` (~L286). Upstream applies
   `-fno-exceptions;-fno-rtti` per-target via `target_compile_options(... ${TRITON_DISABLE_EH_RTTI_FLAGS})`
   inside `add_triton_library()`; emptying the var neutralizes that everywhere at once.
2. **Default symbol visibility.** The `-fvisibility=hidden` line is commented out under
   `if(NOT TRITON_EXT_ENABLED)` (~L290-293). We want default visibility for `libtriton.so`.
3. **No `-Werror`.** `set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -Wno-error -Wno-covered-switch-default ")`
   (~L303). Warnings stay warnings; `-Wno-error` is defensive; `-Wno-covered-switch-default` silences a
   harmless clang enum-switch warning.
4. **`TRITON_EXT_ENABLED` stays OFF** (option decl ~L29-35). Setting it ON both skips
   `-fvisibility=hidden` (we already remove that) **and** defines the preprocessor macro
   `TRITON_EXT_ENABLED=1`, which gates plugin-loader compatibility checks (upstream commits
   `8497c845af`, `6cb844590c`). We don't load Triton plugins → all downside.

**Conflict shape:** *reverse-conflict* — upstream re-introduces the flags we removed (a naive 3-way
merge can silently re-accept the upstream form with no conflict marker). Verify each of the four by
hand every sync; `sync_audit.sh` asserts all four.

Also here (near the top, ~L15-27): **`set(CMAKE_CXX_STANDARD 23)`** — Eugo builds **C++23**, a real
divergence from upstream's `17` (upstream's line kept commented for next-merge visibility); plus
`set(CMAKE_CXX_EXTENSIONS ON)` + `set(CMAKE_POSITION_INDEPENDENT_CODE ON)` replacing upstream's inline
`-fPIC -std=gnu++17` (info.md bullet 5), the `-D__STDC_FORMAT_MACROS` strip (~L230), and
`link_libraries(stdc++fs)` commented out (libstdc++-only, obsolete on modern GCC). `include(ExternalProject)`
kept commented (upstream removed it — convergence).

### 2.2 AMD/ROCm/HIP disabling — `CMakeLists.txt` `TRITON_LIBRARIES` + `lib/**`
In root `CMakeLists.txt`'s `TRITON_LIBRARIES` list, these are commented out with `@EUGO_CHANGE - no
AMD/ROCM support`:
- `# MLIRAMDGPUDialect`, `# MLIRROCDLToLLVMIRTranslation`, `# MLIRGPUToROCDLTransforms`,
  `# LLVMAMDGPUCodeGen`, `# LLVMAMDGPUAsmParser`.

Sibling conversion-library lists:
- `lib/Conversion/TritonGPUToLLVM/CMakeLists.txt` — `# MLIRGPUToROCDLTransforms` commented out.
- `lib/Target/LLVMIR/CMakeLists.txt` — `# MLIRROCDLToLLVMIRTranslation` commented out.

**Conflict shape:** *AMD-marker re-introduction* — upstream adds new AMD/ROCm libs to these lists.
Any new `MLIR*ROCDL*`, `MLIR*AMDGPU*`, `LLVMAMDGPU*` entry must be commented out with a fresh
`@EUGO_CHANGE - no AMD support`. `sync_audit.sh` fails if any of these appear on an **active** line.

### 2.3 AMD directory — `third_party/amd/**`
Entire subtree neutered so it sits on disk but is never built. Each CMakeLists / header wrapped in
`# @EUGO_CHANGE: @begin - no AMD support` … `# @EUGO_CHANGE: @end`:
- `third_party/amd/CMakeLists.txt` and the nested `include/**/CMakeLists.txt` (all commented out).
- Headers `include/Dialect/TritonAMDGPU/IR/Dialect.h`, `include/TritonAMDGPUToLLVM/Passes.h`,
  `include/TritonAMDGPUTransforms/Passes.h` (bodies commented out).

**Conflict shape:** upstream adds files/dirs under `third_party/amd/`. They may sit on disk untouched
but **must not be wired into CMake**. New `add_subdirectory(amd...)` or dialect registration →
comment out + tag. (See `__info.md` "Possible Conflicts" §3 for the authoritative file list.)

### 2.4 Proton HIP/ROCtracer gating — `third_party/proton/**`
Proton is CUDA-only for us; upstream actively develops it with HIP/ROCtracer backends.
- `csrc/lib/Driver/Device.cpp` — `#include "Driver/GPU/HipApi.h"` and the `DeviceType::HIP` branch
  commented out.
- `csrc/lib/Driver/GPU/HipApi.cpp`, `RoctracerApi.cpp`, `Profiler/RocTracer/RoctracerProfiler.cpp`
  — **entire files** commented out inside `@begin/@end`.
- `csrc/lib/Driver/GPU/HsaApi.cpp` — the two `#include`s commented out.
- `csrc/lib/Session/Session.cpp` — the Roctracer include + its return branch commented out.
- `third_party/proton/CMakeLists.txt` — upstream renamed the AMD include guard `ROCTRACER_INCLUDE_DIR`
  → `ROCM_INCLUDE_DIR`. Inside `add_proton_library(name)` the SYSTEM include block
  (`${ROCPROFILER_SDK_INCLUDE_DIR}` + `${ROCM_INCLUDE_DIR}`) and `target_compile_definitions(${name}
  PRIVATE __HIP_PLATFORM_AMD__)` are commented out, and the whole `if(NOT ROCM_INCLUDE_DIR) FATAL_ERROR`
  guard is **commented out too** (it does NOT stay) — so `.eugo/eugo_pip3_install.sh` no longer passes any
  `-DROCTRACER_INCLUDE_DIR` / `-DROCM_INCLUDE_DIR` dummy (dropped). Plus the broader proton neuter (all
  commented-not-deleted, `@EUGO_CHANGE`-tagged): `csrc/lib/Backend/Backend.cpp` (AMD `#include`s + the
  rocprofiler/roctracer/HIP profiler, device, and runtime registrations); the source-list CMakeLists
  exclude the AMD `.cpp`s (`Driver/`: HipApi/HsaApi/Roctracer/Rocprof; `Profiler/`: Roctracer/RocprofSDK;
  `Runtime/`: HipRuntime); `Session.cpp` (AMD includes commented; upstream's registry `makeProfiler`
  taken); and `Dialect/` (`add_subdirectory(ProtonAMDGPUToLLVM)` at both sites + `ProtonAMDGPUToLLVM`
  struck from the `TritonProton` plugin `LINK_LIBS`). `Device.cpp` + `RocTracer/RoctracerProfiler.cpp`
  are upstream-verbatim (registry-based / build-excluded → no marker). **Worked example of §category
  "AMD re-introduction after restructure":** upstream refactored proton from a flat
  `include_directories(...)` / `target_compile_definitions(proton ...)` (the form `__info.md` §3.10
  describes) into the per-target `add_proton_library()` function; the AMD-neutering was *not* carried
  forward in that merge, leaving `__HIP_PLATFORM_AMD__` active until `sync_audit.sh` caught it. Re-applied
  to the new structure. **UNBUILT — verify on next successful build:** this neutering was applied while
  the fork's build is LLVM-blocked (the checkpoint), so proton has not been recompiled since. The
  change is reasoned-inert (nothing active consumes the macro; the ROCtracer include is dead code), but
  confirm proton still compiles the first time the build is unblocked (`eugo-llvm-bump` -> `eugo-build-and-test`).

**Conflict shape:** any new HIP/HSA/ROCtracer include or `__HIP_PLATFORM_AMD__` use. Re-neuter with a
fresh marker. `sync_audit.sh` fails on any active `__HIP_PLATFORM_AMD__`.

### 2.5 App/test gating — `EUGO_TRITON_BUILD_APPS`, `test/**`
We don't build `bin/` CLI apps or the lit/unit test suites (they're not in the wheel and cost ~4×
build time — `__info.md` bullet 4: ~4 min with `bin/` vs ~1 min without).
- `CMakeLists.txt`: our `option(EUGO_TRITON_BUILD_APPS "Build CLI apps from ./bin" OFF)` (~L36);
  FileCheck setup and `add_subdirectory(bin)` gated behind it; upstream's C++ dev-header
  `install(DIRECTORY include/...)` blocks commented out.
- `test/CMakeLists.txt` — `add_lit_testsuite(...)` / `add_lit_testsuites(...)` commented out inside
  `@begin/@end` ("no testing support, will fail if not commented since we're not building `/bin`").
- `test/lib/CMakeLists.txt` — `add_subdirectory(Analysis)` / `add_subdirectory(Dialect)` gated under
  `if (EUGO_TRITON_BUILD_APPS)`. **`Instrumentation/` stays unconditional** — it produces
  `libGPUInstrumentationTestLib.so`, which **is** shipped in the wheel.

**Conflict shape:** upstream unconditionally `add_subdirectory(test)` (we must preserve this flow —
`__info.md` bullet 7 — because the shipped instrumentation lib is built there); keep our inner
gating. Watch for new test targets that should be gated off.

### 2.6 Wheel packaging — `eugo_wrapper.cmake` + `pyproject.toml [tool.scikit-build.wheel]`
- `eugo_wrapper.cmake` (wholly Eugo-owned; `include()`-d at the **very end** of `CMakeLists.txt`,
  must come after all upstream code) applies the wheel layout: installs `triton`+`proton` → `_C/`,
  `GPUInstrumentationTestLib` → `instrumentation/`, `python/triton/**.py`, NVIDIA backend +
  `libdevice.10.bc`, CUDA language extras, proton python, CUDA tools. It defends against upstream's
  `.gitignore` churn (paths that would otherwise be dropped are re-asserted here).
- `pyproject.toml [tool.scikit-build.wheel] exclude = ["triton/_C/include/**"]` — the `install(TARGETS
  triton proton)` drags public C++ headers along; we ship a Python-only wheel, so exclude them
  (excluded **twice** — here and in `eugo_wrapper.cmake`'s `python/triton/` copy).

**Conflict shape:** `eugo_wrapper.cmake` is Eugo-only → never conflicts, but **verify it's still
`include()`-d last** every sync. When upstream reshuffles `.gitignore` or the package layout, add the
newly-dropped paths to the wrapper's `install(DIRECTORY ...)` calls (`__info.md` bullets 3, 10 list
the historically-dropped `python/triton/backends/**`, `language/extra/**`, etc.).

### 2.7 Dynamic version — `pyproject.toml` + `setup.py`
Version is **derived dynamically**, not hard-coded:
```toml
[project]
name = "triton"
dynamic = ["version"]

[tool.scikit-build.metadata.version]
provider = "scikit_build_core.metadata.regex"
input = "setup.py"
regex = '^TRITON_VERSION = "(?P<value>[0-9.]+)"'
```
This matches `setup.py`'s `TRITON_VERSION = "X.Y.Z"` line and captures the bare `X.Y.Z` (dropping the
`+ get_triton_version_suffix()` tail — no git SHA, no `TRITON_WHEEL_VERSION_SUFFIX`), per `__info.md`
bullet 2.2.

**Conflict shape:** upstream edits the `TRITON_VERSION = "..."` line format, or (per `__info.md`
Possible-Conflicts §1) upstream's own `setup.py` gets invoked by pip. Our `pyproject.toml` +
scikit-build-core routing prevents `setup.py` from running as a build script — but scikit-build-core
still **reads** it for the version regex, so `setup.py` must remain present and matchable.
`sync_audit.sh` checks the regex still matches a line in `setup.py`. (This is why `CLAUDE.md §4`'s old
"hard-coded `version = 3.2.0`" note was wrong and was corrected.)

### 2.8 Posterity snapshots — `bin/__eugo_version_for_posterity_*`
`bin/__eugo_version_for_posterity_most_recent_triton_RegisterTritonDialects.h` and the `_older_`
variant (~26 `@EUGO_CHANGE` each) snapshot how AMD/test-pass registration was disabled in prior
commits — a reference trail for "what did we do last time?". **Do not delete during a merge** unless
explicitly intended. They're stable (upstream has no equivalent), so they never conflict.

### 2.9 Eugo-owned files — `.eugo/**`, `CLAUDE.md`, `.claude/skills/**`
Never present upstream → never conflict. Single top-of-file `@EUGO_CHANGE` marker each (`.eugo/*.sh`,
`.eugo/*.md`). `SKILL.md` files carry **no** marker (their YAML frontmatter must be the first line;
they live under `.claude/`, unambiguously ours). These paths are **excluded from the snapshot** (via
the `EXCLUDE_RE` filter in `sync_audit.sh`) because they can't drift against upstream.

---

## §3. Recurring gotchas / per-sync checklist

- **CUDA-only invariant (hard gate).** After resolving, `git grep -n
  "MLIRAMDGPUDialect\|LLVMAMDGPUCodeGen\|LLVMAMDGPUAsmParser\|MLIRROCDLToLLVMIRTranslation\|MLIRGPUToROCDLTransforms\|__HIP_PLATFORM_AMD__"`
  must show **only commented-out lines**. `sync_audit.sh` enforces this.
- **`setup.py` presence, not execution.** Keep `setup.py` so the version regex resolves, but our
  `pyproject.toml`/scikit-build-core routing ensures pip never runs it as a build script (`__info.md`
  Possible-Conflicts §1).
- **`.gitignore` mess.** The old baseline had `*.py` files present on GitHub but untracked by git
  (greyed-out in the GitHub `.` IDE): `python/triton/backends/{__init__,compiler,driver}.py`,
  `python/triton/language/extra/{__init__,libdevice}.py`, etc. `eugo_wrapper.cmake`'s
  `install(DIRECTORY ...)` calls cover these by pattern, so a fresh sync should not need manual
  re-adds — **but verify the wheel contents** (`__info.md` bullets 3, 10).
- **Wheel parity vs PyPI.** To confirm our wheel matches upstream's, unpack the matching PyPI
  `manylinux` x86_64 wheel and `find . ! -path "*__pycache__"` on both, diff the file lists. Ours may
  legitimately **lack** AMD content (`language/extra/hip/`, `backends/amd/`) and vendored NVIDIA
  `bin`/`include`/`lib` (system-provided) — but must not lack anything else, and must not add extras
  (`__info.md` bullet 9).
- **`MLIR_NVPTXCOMPILER_LIB` linkage.** After an LLVM rebuild, `lib/cmake/mlir/MLIRTargets.cmake` may
  reference an absolute `MLIR_NVPTXCOMPILER_LIB` target that isn't exported. The known fix:
  `sed -i 's/\bMLIR_NVPTXCOMPILER_LIB\b/nvptxcompiler_static/g'
  /opt/llvm_toolchain/lib/cmake/mlir/MLIRTargets.cmake`. Owned by `eugo-llvm-bump` (`__info.md`, the
  "@HELP W/ SLAV - POSTPONE FOR LLVM REBUILD" section item 4). This is an LLVM-toolchain-side fix, applied where the toolchain is built
  (protomolecule `dependencies/native/llvm_toolchain/`), not in this repo.
- **LLVM hash / triton↔LLVM lockstep (CRITICAL).** `cmake/llvm-info.json` (`.llvm_hash`) pins the exact
  vanilla `llvm/llvm-project` from-source commit triton is built against — upstream replaced the old
  `cmake/llvm-hash.txt` with this plus `cmake/llvm-build-info.json` (the patched `triton-lang/llvm-project`
  prebuilt-binary source; `eugo-llvm-bump` has the full mechanism). **LLVM has no stable API/ABI across
  versions**, so triton must be built
  against essentially that exact LLVM — too new OR too old breaks it (API → compile errors; ABI →
  links but crashes at runtime). The triton version and the protomolecule LLVM build therefore move in
  **lockstep, never independently**: a merge that advances `cmake/llvm-info.json` REQUIRES rebuilding
  protomolecule's LLVM at the new hash (before/with the merge), AND — conversely — the LLVM you can
  build is the **ceiling** on how new a triton you can take. **Diff the LLVM manifests FIRST on
  every merge** (`git diff HEAD upstream/main -- cmake/llvm-info.json cmake/llvm-build-info.json`): the
  LLVM delta gates whether the whole sync is buildable. **But don't reflexively rebuild:** for a
  *from-source* build (protomolecule builds LLVM + triton together) the "silent ABI crash" risk is really
  a *prebuilt-binary* mismatch concern — from-source fails **loudly** at compile time, so a **small** gap
  (a few days / few-hundred llvm commits) is often buildable. **Try the existing toolchain first** before
  rebuilding (`eugo-llvm-bump` Step 0). Owned by `eugo-llvm-bump`.
- **Marker normalization.** Normalize any legacy `# === @begin: … @EUGO_CHANGE ===` form to the
  canonical `# @EUGO_CHANGE: @begin <reason>` … `# @EUGO_CHANGE: @end` whenever you touch it.
  `sync_audit.sh` warns on legacy forms.
- **No speculative markers** (memory `feedback_no_speculative_markers`). If a conflict resolves to
  upstream **verbatim**, leave it unmarked. `@EUGO_CHANGE` means we actually changed something.
