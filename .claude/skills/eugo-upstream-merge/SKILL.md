---
name: eugo-upstream-merge
description: Use when merging upstream triton-lang/triton:main into the Eugo fork (eugo-inc/triton-4947a95, tracking branch eugo-main) - the periodic CUDA-only catch-up sync. Covers the dated merge branch, merge-not-rebase, ownership-driven conflict resolution, the CUDA-only invariant gate, and the post-merge audit. The deep per-file @EUGO_CHANGE catalog lives in .eugo/upstream_sync_plan.md; the conflict taxonomy + per-file resolution table live in the companion skill eugo-upstream-merge-reference. Activates on "merge upstream", "upstream sync", "catch up to triton main", "resolve EUGO_CHANGE conflicts", "sync triton fork", "post-merge audit".
---

# Upstream merge (triton-lang/triton:main -> eugo-inc/triton-4947a95 eugo-main)

This is a **CUDA-only** fork: AMD/ROCm/HIP is stripped out and must stay out. Every merge resolves a
predictable mix of real Eugo edits (`@EUGO_CHANGE`) and structural churn upstream did to files we
modified. Resolve by **ownership**, never blanket accept-theirs. This skill is the operator's quick
guide; the authoritative data lives in `.eugo/upstream_sync_plan.md` (deep per-file catalog) and
`CLAUDE.md` (the convention). Read `eugo-upstream-merge-reference` alongside this for the conflict
taxonomy and per-file resolution table.

## Workflow

1. **Read first:** `.eugo/upstream_sync_plan.md` §1 (strategy) and §2 (per-file catalog). Do NOT skip
   §2 — it encodes the per-file resolution rules this skill only summarizes.
2. **Clean base:** `git checkout eugo-main && git pull --ff-only origin eugo-main && git status` (must be clean). `eugo-main` is the fork's long-lived tracking branch (upstream is `triton-lang/triton:main`).
3. **Fetch + branch** (§1.1, §1.3):
   ```bash
   git fetch upstream
   [ "$(git rev-parse --is-shallow-repository)" = true ] && git fetch upstream --unshallow
   UPSTREAM_SHA=$(git rev-parse --short upstream/main)
   git checkout -b "<initials>/feat/$(date +%m-%d-%y)-merge-upstream"   # fill in <initials>, e.g. bwl1289/feat/05-04-26-merge-upstream
   ```
4. **Check the LLVM delta BEFORE you commit to the merge** — triton and LLVM are ABI-locked in
   lockstep, so this gates whether the merge is even buildable:
   ```bash
   git diff HEAD upstream/main -- cmake/llvm-info.json cmake/llvm-build-info.json
   ```
   If it moved, protomolecule's LLVM toolchain must be rebuilt at the new hash (and the LLVM you can
   build is the ceiling on how new a triton you can take). Decide the LLVM rebuild here, up front —
   don't discover it post-merge at build time. Route through `eugo-llvm-bump`.
5. **Merge, never rebase** (§1.2): `git merge upstream/main`. **No `--rebase`, no `--squash`.** The
   `--no-ff` merge commit is load-bearing.
6. **Resolve highest-risk first** (§1.4): root `CMakeLists.txt` -> `pyproject.toml` ->
   `third_party/proton/**` -> `third_party/amd/**` + `lib/Conversion|Target/**` -> `test/**` ->
   the long tail (usually clean take-theirs). Commit per-file/per-group so review is bisectable.
7. **Never stage without approval** (§1.6): leave resolved files modified-but-unstaged and report.
   `git checkout --ours/--theirs`, Edit, Write are fine — they don't touch the index. Do NOT
   `git add`/`commit`/`push` until the maintainer says so (memory `feedback_no_git_mutations`).

## Ownership classes

| Class | Action | Examples |
|---|---|---|
| OURS-ALWAYS (Eugo-owned) | keep-ours; never conflicts | `eugo_wrapper.cmake`, `.eugo/**`, `.claude/skills/**`, `CLAUDE.md` |
| CASE-BY-CASE | manual merge | any file containing `@EUGO_CHANGE` — resolutions in `.eugo/upstream_sync_plan.md` §2 |
| UPSTREAM-OWNED | accept-theirs | files with **no** `@EUGO_CHANGE` (the vast majority) — `test/**` and `bin/**` EXCEPT our gated `@EUGO_CHANGE` blocks |
| POSTERITY | keep-ours; never delete on a merge | `bin/__eugo_version_for_posterity_*` (§2.8) |

**Convergence over divergence** (§1.4): every `@EUGO_CHANGE` is recurring merge-conflict debt. If
upstream now does the same thing natively (e.g. gates AMD behind their own option), **drop** our
marker — with intent, and note it in the merge commit body. Each merge should aim to net-reduce
annotation debt, never silently grow it.

## The CUDA-only invariant (hard gate)

Anything that re-enables AMD/ROCm/HIP is a regression even if it merges cleanly. The recurring
touch-points (full detail in `eugo-upstream-merge-reference` + `.eugo/upstream_sync_plan.md` §2.2-2.4):

- Root `CMakeLists.txt` `TRITON_LIBRARIES`: new `MLIR*AMDGPU*`, `MLIR*ROCDL*`, `LLVMAMDGPU*` entries
  must be commented out with a fresh `@EUGO_CHANGE - no AMD support`.
- `third_party/amd/**`: new files may sit on disk but must NOT be wired into CMake.
- `third_party/proton/**`: new HIP/HSA/ROCtracer includes or `__HIP_PLATFORM_AMD__` uses must be
  re-neutered.

Verify with the audit (below): its CUDA-only check flags an active occurrence of the five MLIR/LLVM AMD
link tokens plus `__HIP_PLATFORM_AMD__` in built files (language-aware, so a C `#define`/`#ifdef` counts
as active, not a comment). It does NOT tokenize ROCtracer/HIP/HSA *includes* — a re-introduced
`#include "roctracer/..."` or HIP header must be caught by eye / at build time.

## Post-merge verification (MUST-PASS)

```bash
# 1. The gating audit — read-only, must exit 0 (see eugo-cmake-review for what each check means).
bash .eugo/sync_audit.sh

# 2. If you INTENTIONALLY changed an @EUGO_CHANGE count (added/dropped a divergence), refresh the
#    snapshot and re-verify, then commit it in the SAME commit as the count change.
bash .eugo/sync_audit.sh snapshot
bash .eugo/sync_audit.sh verify

# 3. Final scrubs.
git status
git grep -n '<<<<<<<\|=======\|>>>>>>>' | head
```

Then run `eugo-build-and-test` — a clean `pip3 install` via `.eugo/eugo_pip3_install.sh` is the
end-to-end check. **Expect the build to be blocked on LLVM** if upstream advanced `cmake/llvm-info.json`
past the prebuilt `/opt/llvm_toolchain` (this is what stalled the May-4 merge at commit `dcac7c6b91`,
"cant test without updated llvm but ready"). Route that through `eugo-llvm-bump`.

## PR

```bash
git push -u origin "<branch>"
gh pr create --base eugo-main --title "merge: upstream@${UPSTREAM_SHA}" --body "..."
```
PR body should list: the upstream SHA range (`git log --oneline <old-base>..upstream/main`
summarized), any `@EUGO_CHANGE` markers added/removed/relocated, and any CUDA-only near-misses.
**Merge the PR with a merge commit — not squash, not rebase.**

## Known failure modes

| Signature | Fix |
|---|---|
| `sync_audit.sh`: "counts drifted from snapshot", no intentional change | A merge clobbered a marker. Find the file in the diff, restore the marker, re-run. If the change WAS intentional: `bash .eugo/sync_audit.sh snapshot` and commit it. |
| `sync_audit.sh`: "ACTIVE AMD token" | A merge re-introduced an AMD/ROCm/HIP construct on a live line. Comment it out + tag `@EUGO_CHANGE - no AMD support` (see `.eugo/upstream_sync_plan.md` §2.2-2.4). |
| `sync_audit.sh`: "@begin=N @end=M (unbalanced)" | A conflict resolution deleted one side of a block marker. Re-anchor both around the divergence. |
| Build fails: version won't resolve | Upstream changed `setup.py`'s `TRITON_VERSION = "..."` line; the pyproject regex no longer matches. See `eugo-cmake-review` / `.eugo/upstream_sync_plan.md` §2.7. |
| Build blocked: LLVM too old | Upstream bumped `cmake/llvm-info.json`. Rebuild the toolchain — `eugo-llvm-bump`. |
| Tempted to `git rebase` to "clean up" | Stop. The merge commit is load-bearing (§1.2). |

## Related

- `.eugo/upstream_sync_plan.md` — the deep per-file catalog (read §1 + §2 before any merge)
- `eugo-upstream-merge-reference` — conflict taxonomy + per-file resolution table (cites the plan)
- `eugo-cmake-review` — pre-commit CMake / `@EUGO_CHANGE` / build-flag audit after the merge
- `eugo-build-and-test` — the post-merge build + smoke-test gate
- `eugo-llvm-bump` — when the merge bumps `cmake/llvm-info.json` and the build needs a newer LLVM
- `CLAUDE.md` — the always-loaded `@EUGO_CHANGE` convention + build-flag policy
