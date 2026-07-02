---
name: eugo-llvm-bump
description: Use when an upstream merge advances triton's required LLVM past the prebuilt toolchain and the build is blocked (the "cant test without updated llvm" checkpoint). Covers the cmake/llvm-info.json + cmake/llvm-build-info.json pin mechanism (upstream removed the old cmake/llvm-hash.txt), detecting the mismatch vs /opt/llvm_toolchain, rebuilding the toolchain via protomolecule dependencies/native/llvm_toolchain, the MLIR_NVPTXCOMPILER_LIB fixup, bumping llvm-info.json, and rebuilding. Activates on "update llvm", "bump llvm hash", "llvm-info.json", "llvm-build-info.json", "llvm-hash", "cant test without updated llvm", "rebuild llvm toolchain", "MLIR_NVPTXCOMPILER_LIB", "stale llvm toolchain".
---

# Bump the LLVM toolchain for the Eugo triton fork

Triton pins the exact LLVM commit it builds against; the Eugo build feeds a **prebuilt** toolchain at
`EUGO_LLVM_PATH` (default `/opt/llvm_toolchain`) via `-DLLVM_SYSPATH`. When an upstream merge advances
the required LLVM past what the prebuilt toolchain was built at, the build is blocked until the
toolchain is rebuilt — this is exactly what stalled the May-4 merge at commit `dcac7c6b91` ("cant test
without updated llvm but ready").

## The pin mechanism (upstream removed `cmake/llvm-hash.txt`)

Upstream replaced the single `cmake/llvm-hash.txt` with **two** JSON manifests (commit `7190a1c3c7`,
"Track each LLVM build separately"). Know which is which:

- **`cmake/llvm-info.json`** — the **from-source** target. `{ "llvm_hash": "<vanilla llvm/llvm-project
  commit>", "build_number": N, "sha256sum": {<prebuilt-binary hashes per platform>} }`. Triton's own
  `scripts/build-llvm-project.sh` reads `jq -r '.llvm_hash'` from it and builds **vanilla**
  `github.com/llvm/llvm-project` at that commit; `CMakeLists.txt` also consumes it (via
  `build_helpers.py`). **This is the commit protomolecule should build**, because protomolecule builds
  vanilla LLVM from source.
- **`cmake/llvm-build-info.json`** — the **prebuilt-binary** source. `{ "llvm_hash": "<triton-lang/
  llvm-project fork commit>", "repository": "triton-lang/llvm-project", "build_number": N }`. This is a
  **patched fork** (local LLVM reverts for regressions that break triton) triton uses to distribute
  prebuilt LLVM binaries, so CI doesn't rebuild LLVM. Its commit is typically **newer** than
  `llvm-info.json`'s and is NOT vanilla.

**Which to target:** protomolecule (from-source, vanilla) targets **`llvm-info.json`'s `.llvm_hash`**.
The reverts in `llvm-build-info.json` most often address llvm regressions *after* the `llvm-info.json`
commit, so a vanilla from-source build of `llvm-info.json` is usually clean — but if the build hits an
llvm regression, check `triton-lang/llvm-project`'s reverts at the `llvm-build-info.json` commit.

**Scope, honestly.** The toolchain itself is **not** built in this repo — it's produced by
**protomolecule** at `dependencies/native/llvm_toolchain/` (its own `setup` recipe, `AGENTS.md`,
`info.md`, `meta.json`). This skill owns the triton-side detection + the manifest bump + the known
post-build fixups; the toolchain build proper is a protomolecule task, referenced not duplicated.

## Why this is a lockstep constraint (LLVM has no stable ABI)

Triton is **tightly version-coupled to LLVM**: it builds against the MLIR/LLVM libraries and pins the
exact LLVM commit it was written against. LLVM does **not** promise a stable C++ API or ABI across
versions, so triton must be built against essentially that exact LLVM — **too new OR too old breaks
it**. A mismatched API surfaces loudly as compile errors (moved/renamed/retyped symbols); a mismatched
ABI is worse and quieter — it can link and then crash at runtime. The coupling is **bidirectional**,
and the two versions move in **lockstep**, never independently:

- **Forward (this skill's usual trigger):** a triton merge that advances `cmake/llvm-info.json`
  REQUIRES rebuilding protomolecule's LLVM at the new hash before/with the merge. You cannot ship a
  triton merge whose LLVM you have not built.
- **Ceiling:** conversely, the LLVM you can/will build in protomolecule is the **ceiling** on how new a
  triton you can take. If LLVM is pinned for other protomolecule consumers, you cannot merge a triton
  that needs a newer one — pick the triton merge target and the LLVM build together, as one decision.
- **Practical rule:** on every upstream merge, **diff the LLVM manifests first**
  (`git diff HEAD upstream/main -- cmake/llvm-info.json cmake/llvm-build-info.json`). The LLVM delta
  gates the whole sync — it decides whether the merge is even buildable — so it is a front-of-merge
  decision, not a post-merge afterthought.

## How absolute is this? (why "try the existing LLVM first" is right)

The scary "links then crashes at runtime" (silent ABI mismatch) failure above is really a
**prebuilt-binary mismatch** risk — building triton against LLVM-A's *headers* but linking LLVM-B's
*binaries*. Protomolecule builds LLVM **and** triton **from source at the same commit**, so there is no
binary mismatch: the only failure mode is **loud compile errors** if triton uses an MLIR/LLVM API that
changed between the LLVM you built and the one triton pins. And triton pins an exact commit because
that's what it *tests* — nearby commits usually build fine. So a **small** gap (a few days / a few
hundred llvm commits) is often buildable, and a failed compile names the exact APIs. **Try the existing
toolchain before rebuilding (Step 0).** Rebuild only if the gap is large or the try fails with more than
a few small API breaks.

## Step 0 — try the existing toolchain FIRST (before rebuilding)

Before committing to an LLVM rebuild, just try to compile the merge against whatever `/opt/llvm_toolchain`
already is. **Runs in the protomolecule Linux + CUDA build env** (not on a dev mac — no CUDA/toolchain there):

```bash
# 1. See the gap you're betting on (small = good odds; from-source fails loudly, not silently):
jq -r '.llvm_hash' cmake/llvm-info.json                                                    # what triton pins
jq -r '.version.commit' protomolecule/dependencies/native/llvm_toolchain/meta.json         # what's built
# Compare the two commits' distance/dates (e.g. llvm/llvm-project GitHub "compare" view).

# 2. Just build — NO llvm rebuild, against the existing toolchain:
export EUGO_LLVM_PATH=/opt/llvm_toolchain
export EUGO_CUDA_PATH=/usr/local/cuda
bash .eugo/eugo_pip3_install.sh 2>&1 | tee /tmp/triton_try_build.log
```

Outcomes:
- **Compiles + links** → done. The wheel is internally consistent with the built LLVM (no binary
  mismatch), so it runs. You skipped the rebuild entirely.
- **A few compile errors** (`no member named X`, moved/renamed MLIR symbols) → the gap crossed a small
  API change. Either patch the handful of call sites (`@EUGO_CHANGE`) or bump to triton's pinned commit
  (steps 1-4), whichever is cleaner.
- **Many errors / hard link failure on an LLVM lib** → the gap is too big; rebuild LLVM at triton's
  pinned `cmake/llvm-info.json` commit (steps 1-4).

## 1. Detect the mismatch
```bash
# What triton requires now (in this fork, after the merge) — the vanilla from-source commit:
jq -r '.llvm_hash' cmake/llvm-info.json

# What upstream requires at the SHA you merged:
git show upstream/main:cmake/llvm-info.json | jq -r '.llvm_hash'

# (Reference only) the patched-fork prebuilt-binary commit — NOT what protomolecule builds:
jq -r '.llvm_hash + "  @ " + .repository' cmake/llvm-build-info.json

# What the prebuilt toolchain was actually built at (record kept by protomolecule):
#   protomolecule/dependencies/native/llvm_toolchain/meta.json  (.version.commit)
#   or inspect the toolchain: llvm-config --version / the build manifest under /opt/llvm_toolchain
```
If `llvm-info.json`'s `.llvm_hash` (post-merge) differs from what `/opt/llvm_toolchain` was built at,
the toolchain must be rebuilt before `eugo-build-and-test` can succeed. If they match, LLVM is not your
blocker — look elsewhere (`eugo-build-and-test` failure table).

## 2. Rebuild the toolchain (protomolecule)
Hand off to protomolecule's LLVM toolchain recipe — do **not** try to build LLVM from this repo:
- Recipe + rationale: `protomolecule/dependencies/native/llvm_toolchain/{AGENTS.md,info.md,setup}`;
  its pinned commit lives in `meta.json` `.version.commit` (vanilla `llvm/llvm-project`).
- Build LLVM at the **new** commit from `cmake/llvm-info.json`'s `.llvm_hash`, targeting the same CUDA
  and arch matrix the fork uses.
- Install/stage it where the fork expects it (`EUGO_LLVM_PATH`, default `/opt/llvm_toolchain`).

## 3. Apply the `MLIR_NVPTXCOMPILER_LIB` fixup
After the rebuild, MLIR's generated CMake config can reference an absolute, unexported
`MLIR_NVPTXCOMPILER_LIB` target that downstream (triton) can't resolve at link time. Known fix
(`.eugo/upstream_sync_plan.md` §3; protomolecule triton `__info.md`, the "@HELP W/ SLAV - POSTPONE FOR
LLVM REBUILD" section, item 4 — the `sed`-fix is spelled out there):
```bash
sed -i 's/\bMLIR_NVPTXCOMPILER_LIB\b/nvptxcompiler_static/g' \
  /opt/llvm_toolchain/lib/cmake/mlir/MLIRTargets.cmake
# The actual static lib is provided by CUDA, e.g.
#   $CUDA/targets/<arch>-linux/lib/libnvptxcompiler_static.a
```
This is a toolchain-side patch (applied where the toolchain is built/staged), not a triton source
change. If a future LLVM release exports the target properly, this fixup can be retired.

## 4. Confirm the manifest and rebuild
```bash
# The LLVM manifests are upstream-owned (accept-theirs on a merge — we don't diverge them, we just need
# the toolchain to match). After the merge they're already upstream's values; just confirm they match
# the rebuilt toolchain:
jq -r '.llvm_hash' cmake/llvm-info.json                # must equal protomolecule meta.json .version.commit
git show upstream/main:cmake/llvm-info.json | jq -r '.llvm_hash'   # sanity: same as ours post-merge

# Then rebuild the fork against the new toolchain:
export EUGO_LLVM_PATH=/opt/llvm_toolchain
bash .eugo/eugo_pip3_install.sh        # see eugo-build-and-test
```
`cmake/llvm-info.json` / `cmake/llvm-build-info.json` carry no `@EUGO_CHANGE` marker — we track
upstream's values verbatim, so they don't appear in the annotation snapshot.

## Known failure modes

| Signature | Fix |
|---|---|
| Build/link fails after a merge that touched `cmake/llvm-info.json` | Toolchain is stale — rebuild at the new hash (steps 2-4). |
| `undefined reference` / unresolved `MLIR_NVPTXCOMPILER_LIB` at link | Apply the sed fixup (step 3) on the rebuilt toolchain. |
| Vanilla `llvm-info.json` build hits an LLVM regression triton reverted | Check `triton-lang/llvm-project` reverts at the `cmake/llvm-build-info.json` commit; apply/port the relevant revert into the protomolecule LLVM build. |
| `llvm-info.json` matches the toolchain but build still fails | LLVM is not the blocker — see `eugo-build-and-test` failure table (CUDA/CUPTI, version regex, wheel layout). |
| Looking for `cmake/llvm-hash.txt` (doesn't exist) | Upstream removed it in `7190a1c3c7`; use `cmake/llvm-info.json` (from-source) + `cmake/llvm-build-info.json` (prebuilt). |
| Toolchain rebuild instructions unclear / arch mismatch | Consult `protomolecule/dependencies/native/llvm_toolchain/AGENTS.md` + `info.md`; this repo only pins the hash. |

## Related

- `eugo-build-and-test` — the build the toolchain feeds; run it after the bump
- `eugo-upstream-merge` — the merge that advances `cmake/llvm-info.json` (its step 4 diffs the manifests)
- `.eugo/upstream_sync_plan.md` §3 — the `MLIR_NVPTXCOMPILER_LIB` note + LLVM-pin gotcha
- `protomolecule/dependencies/native/llvm_toolchain/` — where the toolchain is actually built
