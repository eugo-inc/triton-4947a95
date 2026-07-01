---
name: eugo-cmake-review
description: Use when reviewing or before committing CMake / build-config changes in the Eugo triton fork. Verifies the four non-negotiable build-flag overrides, @EUGO_CHANGE annotation discipline, the CUDA-only invariant, the eugo_wrapper.cmake include, and the dynamic version regex. The machine-checkable subset (@begin/@end balance, the four build flags, CUDA-only, wrapper-include presence, version regex, annotation-count drift) is gated by .eugo/sync_audit.sh; reason-required, comment-out-over-delete, and include-last are verified by hand per CLAUDE.md. Activates on "review cmake changes", "check EUGO_CHANGE blocks", "validate cmake", "pre-commit cmake audit", "annotation drift", "sync_audit", "build flag policy", "run the audit".
---

# Eugo CMake review (pre-commit)

## Purpose
Catch the recurring failure modes in the fork's CMake / build-config divergence before they hit the
index: a lost build-flag override, a malformed or dropped `@EUGO_CHANGE` marker, an accidental
AMD/ROCm re-enable, a broken wheel layout, or a version regex that no longer resolves. The automated
backbone is `.eugo/sync_audit.sh`; the durable per-file catalog is `.eugo/upstream_sync_plan.md` §2.

## Run the audit first
```bash
bash .eugo/sync_audit.sh            # all read-only checks; exit 0 = clean
bash .eugo/sync_audit.sh verify     # only the annotation-count drift check
bash .eugo/sync_audit.sh snapshot   # regenerate the frozen count table (only on intentional changes)
```
If any check FAILs, fix it before staging. Do NOT silence a check by editing `sync_audit.sh` unless
the underlying invariant genuinely changed (and `.eugo/upstream_sync_plan.md` is updated in the same
commit).

## The four non-negotiable build-flag overrides (`CMakeLists.txt` ~L280-308)
The maintainer has been explicit these are non-negotiable (memory `feedback_build_flags`;
`CLAUDE.md` "Build-flag policy"). Inside `if(NOT MSVC)`:

1. **Exceptions + RTTI propagate** — `set(TRITON_DISABLE_EH_RTTI_FLAGS "")` (~L286). Upstream applies
   `-fno-exceptions`/`-fno-rtti` per-target via that var; emptying it neutralizes them everywhere.
2. **Default symbol visibility** — the `-fvisibility=hidden` line stays **commented out** under
   `if(NOT TRITON_EXT_ENABLED)` (~L290-293).
3. **No `-Werror`** — `... -Wno-error -Wno-covered-switch-default ` (~L303). Warnings stay warnings.
4. **`TRITON_EXT_ENABLED` stays OFF** — option default OFF (~L29-35). Setting it ON also defines the
   `TRITON_EXT_ENABLED=1` macro that gates plugin-loader checks (upstream `8497c845af`, `6cb844590c`);
   we don't load plugins, so it's all downside. **Never** flip it ON as a shortcut to skip visibility.

If upstream restructures this block, port all four into the new structure with fresh
`@EUGO_CHANGE: @begin/@end` markers. `sync_audit.sh`'s build-flag check asserts all four.

## `@EUGO_CHANGE` annotation conventions
Every divergence from upstream MUST be annotated with a reason describing **why** (not what — the diff
shows the what). Two forms:

```cmake
# @EUGO_CHANGE: @begin <reason describing why this divergence exists>
...modified or added cmake...
# @EUGO_CHANGE: @end
```
```cmake
# MLIRAMDGPUDialect # @EUGO_CHANGE - no AMD support
```

Rules (`CLAUDE.md §1`):
- The reason is required. "Eugo change" is not a reason.
- Every `@begin` has a matching `@end` in the same file (`sync_audit.sh` enforces balance).
- **Prefer commenting-out over deleting** upstream code: a commented block forces a real conflict next
  sync when upstream edits those lines, surfacing the decision instead of auto-resolving silently.
- **Don't drop markers during a merge.** If resolution moves the surrounding code, re-anchor the
  markers — don't delete them.
- **No speculative markers** (memory `feedback_no_speculative_markers`): if a conflict resolves to
  upstream verbatim, leave it unmarked. `@EUGO_CHANGE` means we actually changed something.
- **Normalize legacy forms** (`# === @begin ... @EUGO_CHANGE ===`) to the canonical
  `# @EUGO_CHANGE: @begin/@end` when you touch them (`sync_audit.sh` warns on legacy forms).

## CUDA-only invariant
No CMake change may re-enable AMD/ROCm/HIP. After editing, confirm:
```bash
git grep -n "MLIRAMDGPUDialect\|LLVMAMDGPUCodeGen\|LLVMAMDGPUAsmParser\|MLIRROCDLToLLVMIRTranslation\|MLIRGPUToROCDLTransforms\|__HIP_PLATFORM_AMD__"
```
The **authoritative, scoped** check is `bash .eugo/sync_audit.sh` (its `check_cuda_only`): it fails on
any *active* occurrence of the five MLIR/LLVM AMD link tokens plus `__HIP_PLATFORM_AMD__` in **built** files,
using language-aware comment detection (in C/C++/CUDA a leading `#` is a preprocessor directive, NOT a
comment) and excluding docs, the vendored `third_party/amd/**` tree, `python/test/**`, and the
`bin/__eugo_version_for_posterity_*` snapshots. The raw `git grep` above is a fast eyeball but is NOT
equivalent — it also surfaces benign hits in vendored AMD hip headers, test fixtures, and prose, so
trust the audit, not the bare grep. New AMD link entries / dialect registrations / HIP defines get
commented out + tagged (Plan §2.2-2.4). (The audit does not tokenize ROCtracer/HIP/HSA *includes* —
catch a re-introduced `#include "roctracer/..."` by eye / at build time.)

## Wheel-layout invariants
- `include(eugo_wrapper.cmake)` MUST be the **last** thing in `CMakeLists.txt` (it applies the wheel
  layout on top of all upstream targets). `sync_audit.sh` checks the include is present.
- New `install(...)` blocks upstream adds for C++ dev headers under `include/` should stay commented
  (we ship a Python-only wheel); the `triton/_C/include/**` exclude in `pyproject.toml
  [tool.scikit-build.wheel]` stays. When upstream drops package `*.py` files via `.gitignore`, add the
  path to `eugo_wrapper.cmake`'s `install(DIRECTORY ...)`. Plan §2.6.

## Dynamic version regex
`pyproject.toml` derives the version dynamically — it is **not** hard-coded:
```toml
[tool.scikit-build.metadata.version]
provider = "scikit_build_core.metadata.regex"
input = "setup.py"
regex = '^TRITON_VERSION = "(?P<value>[0-9.]+)"'
```
On any merge touching `pyproject.toml` or `setup.py`, confirm the regex still matches a
`TRITON_VERSION = "X.Y.Z"` line in `setup.py`. Keep `setup.py` present (the regex reads it) even
though pip must never run it as a build script. `sync_audit.sh`'s version check asserts the match.
Plan §2.7.

## Snapshot discipline
`.eugo/eugo_change_snapshot.txt` is a per-file `@EUGO_CHANGE` count table (wholly-Eugo-owned paths
excluded — they can't drift). When you **intentionally** add/remove a divergence:
```bash
bash .eugo/sync_audit.sh snapshot
git diff .eugo/eugo_change_snapshot.txt   # sanity-check the delta
```
Commit the refreshed snapshot in the **same** commit as the count change. Unexplained drift is
reviewer-blocking — it usually means a merge silently clobbered a marker.

## Known failure modes

| Signature | Fix |
|---|---|
| `sync_audit.sh`: build-flag check FAIL | One of the four overrides was lost in a merge — restore it (§ above, Plan §2.1). |
| `@begin=N @end=M (unbalanced)` | A conflict deleted one marker side. Re-anchor both around the divergence. |
| `counts drifted from snapshot` (unintended) | A merge clobbered a marker — restore it. If intended: `sync_audit.sh snapshot` + commit. |
| `ACTIVE AMD token` | AMD/ROCm construct on a live line — comment out + tag (Plan §2.2-2.4). |
| `CMakeLists.txt does not include(eugo_wrapper.cmake)` | Re-add the include as the LAST line of `CMakeLists.txt`. |
| `no 'TRITON_VERSION = "X.Y.Z"' line in setup.py` | Upstream changed the version line; update the pyproject regex or restore the line. Plan §2.7. |
| Tempted to set `TRITON_EXT_ENABLED=ON` to skip `-fvisibility=hidden` | Don't — it also enables the plugin-loader macro. Remove the flag directly instead. |

## Related

- `.eugo/sync_audit.sh` — the automated audit this skill drives
- `.eugo/upstream_sync_plan.md` §2 — the per-file catalog behind each rule
- `eugo-upstream-merge` — the merge workflow that produces the changes you review here
- `eugo-upstream-merge-reference` — conflict taxonomy + per-file resolution table
- `CLAUDE.md` — the `@EUGO_CHANGE` convention + build-flag policy (source of truth)
