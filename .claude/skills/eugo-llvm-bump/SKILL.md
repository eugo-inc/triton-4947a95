---
name: eugo-llvm-bump
description: Use when an upstream merge advances triton's required LLVM past the prebuilt toolchain and the build is blocked (the "cant test without updated llvm" checkpoint). Covers detecting the cmake/llvm-hash.txt mismatch vs /opt/llvm_toolchain, rebuilding the toolchain via protomolecule dependencies/native/llvm_toolchain, the MLIR_NVPTXCOMPILER_LIB fixup, bumping cmake/llvm-hash.txt, and rebuilding. Activates on "update llvm", "bump llvm hash", "llvm-hash.txt", "cant test without updated llvm", "rebuild llvm toolchain", "MLIR_NVPTXCOMPILER_LIB", "stale llvm toolchain".
---

# Bump the LLVM toolchain for the Eugo triton fork

Triton pins the exact LLVM commit it builds against in `cmake/llvm-hash.txt`. The Eugo build feeds a
**prebuilt** toolchain at `EUGO_LLVM_PATH` (default `/opt/llvm_toolchain`) via `-DLLVM_SYSPATH`. When
an upstream merge advances the required hash past what the prebuilt toolchain was built at, the build
is blocked until the toolchain is rebuilt at the new commit — this is exactly what stalled the May-4
merge at commit `dcac7c6b91` ("cant test without updated llvm but ready").

**Scope, honestly.** The toolchain itself is **not** built in this repo — it's produced by
**protomolecule** at `dependencies/native/llvm_toolchain/` (its own `setup` recipe, `AGENTS.md`,
`info.md`, `meta.json`). This skill owns the triton-side detection + the `cmake/llvm-hash.txt` bump +
the known post-build fixups; the toolchain build proper is a protomolecule task, referenced not
duplicated.

## Why this is a lockstep constraint (LLVM has no stable ABI)

Triton is **tightly version-coupled to LLVM**: it builds against the MLIR/LLVM libraries and pins the
exact LLVM commit it was written against in `cmake/llvm-hash.txt`. LLVM does **not** promise a stable
C++ API or ABI across versions, so triton must be built against essentially that exact LLVM — **too new
OR too old breaks it**. A mismatched API surfaces loudly as compile errors (moved/renamed/retyped
symbols); a mismatched ABI is worse and quieter — it can link and then crash at runtime. The coupling
is therefore **bidirectional**, and the two versions move in **lockstep**, never independently:

- **Forward (this skill's usual trigger):** a triton merge that advances `cmake/llvm-hash.txt` REQUIRES
  rebuilding protomolecule's LLVM at the new hash before/with the merge. You cannot ship a triton merge
  whose LLVM you have not built.
- **Ceiling:** conversely, the LLVM you can/will build in protomolecule is the **ceiling** on how new a
  triton you can take. If LLVM is pinned for other protomolecule consumers, you cannot merge a triton
  that needs a newer one — pick the triton merge target and the LLVM build together, as one decision.
- **Practical rule:** on every upstream merge, **diff `cmake/llvm-hash.txt` first**
  (`git diff HEAD upstream/main -- cmake/llvm-hash.txt`). The LLVM delta gates the whole sync — it
  decides whether the merge is even buildable — so it is a front-of-merge decision, not a post-merge
  afterthought.

## 1. Detect the mismatch
```bash
# What triton requires now (in this fork, after the merge):
cat cmake/llvm-hash.txt

# What upstream requires at the SHA you merged:
git show upstream/main:cmake/llvm-hash.txt

# What the prebuilt toolchain was actually built at (record kept by protomolecule):
#   protomolecule/dependencies/native/llvm_toolchain/meta.json  (version/commit field)
#   or inspect the toolchain: llvm-config --version / the build manifest under /opt/llvm_toolchain
```
If `cmake/llvm-hash.txt` (post-merge) differs from what `/opt/llvm_toolchain` was built at, the
toolchain must be rebuilt before `eugo-build-and-test` can succeed. If they match, LLVM is not your
blocker — look elsewhere (`eugo-build-and-test` failure table).

## 2. Rebuild the toolchain (protomolecule)
Hand off to protomolecule's LLVM toolchain recipe — do **not** try to build LLVM from this repo:
- Recipe + rationale: `protomolecule/dependencies/native/llvm_toolchain/{AGENTS.md,info.md,setup}`.
- Build LLVM at the **new** commit from `cmake/llvm-hash.txt`, targeting the same CUDA and arch matrix
  the fork uses.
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

## 4. Bump `cmake/llvm-hash.txt` and rebuild
```bash
# Take upstream's hash for the merged SHA (this is a CASE where accept-theirs is usually right —
# triton's LLVM pin is upstream-owned; we don't diverge it, we just need the toolchain to match).
git show upstream/main:cmake/llvm-hash.txt > cmake/llvm-hash.txt
# (If it merged cleanly, it's already correct — just confirm it matches the rebuilt toolchain.)

# Then rebuild the fork against the new toolchain:
export EUGO_LLVM_PATH=/opt/llvm_toolchain
bash .eugo/eugo_pip3_install.sh        # see eugo-build-and-test
```
`cmake/llvm-hash.txt` carries no `@EUGO_CHANGE` marker — we track upstream's value verbatim, so it
does not appear in the annotation snapshot.

## Known failure modes

| Signature | Fix |
|---|---|
| Build/link fails after a merge that touched `cmake/llvm-hash.txt` | Toolchain is stale — rebuild at the new hash (steps 2-4). |
| `undefined reference` / unresolved `MLIR_NVPTXCOMPILER_LIB` at link | Apply the sed fixup (step 3) on the rebuilt toolchain. |
| `llvm-hash.txt` matches the toolchain but build still fails | LLVM is not the blocker — see `eugo-build-and-test` failure table (CUDA/CUPTI, version regex, wheel layout). |
| Toolchain rebuild instructions unclear / arch mismatch | Consult `protomolecule/dependencies/native/llvm_toolchain/AGENTS.md` + `info.md`; this repo only pins the hash. |

## Related

- `eugo-build-and-test` — the build the toolchain feeds; run it after the bump
- `eugo-upstream-merge` — the merge that advances `cmake/llvm-hash.txt`
- `.eugo/upstream_sync_plan.md` §3 — the `MLIR_NVPTXCOMPILER_LIB` note + LLVM-pin gotcha
- `protomolecule/dependencies/native/llvm_toolchain/` — where the toolchain is actually built
