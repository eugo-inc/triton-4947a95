#!/usr/bin/env bash
# @EUGO_CHANGE
# .eugo/sync_audit.sh — read-only audit that gates an upstream merge of the Eugo triton fork.
#
# CUDA-only fork of triton-lang/triton (see CLAUDE.md and .eugo/upstream_sync_plan.md). This script
# codifies the post-merge checklist so a sync can't silently regress our @EUGO_CHANGE discipline,
# the four build-flag overrides, or the CUDA-only invariant.
#
# Usage:
#   bash .eugo/sync_audit.sh              # run all checks (read-only). Exit 0 = clean.
#   bash .eugo/sync_audit.sh snapshot     # regenerate .eugo/eugo_change_snapshot.txt (a file write)
#   bash .eugo/sync_audit.sh verify       # only the annotation-count drift check
#
# It is READ-ONLY except for the `snapshot` subcommand. It never touches the git index — run it
# freely mid-merge. See `eugo-cmake-review` and `eugo-upstream-merge` skills for how to act on
# failures.

set -uo pipefail   # deliberately NOT `set -e`: run every check, aggregate results, exit at the end.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

MARKER="@EUGO_CHANGE"
SNAPSHOT_FILE=".eugo/eugo_change_snapshot.txt"

# Wholly-Eugo-owned paths: they never exist upstream, so their @EUGO_CHANGE counts cannot drift
# during a merge. Excluded from the count snapshot (covered by the file-presence check instead).
EXCLUDE_RE='^(CLAUDE\.md|\.claude/|\.eugo/|eugo_wrapper\.cmake)'

# Tokens that must remain CUDA-only-safe: they may appear ONLY on commented-out lines.
AMD_TOKENS='MLIRAMDGPUDialect|LLVMAMDGPUCodeGen|LLVMAMDGPUAsmParser|MLIRROCDLToLLVMIRTranslation|MLIRGPUToROCDLTransforms|__HIP_PLATFORM_AMD__'

fail=0
warn=0
red()   { printf '\033[31m%s\033[0m\n' "$*"; }
grn()   { printf '\033[32m%s\033[0m\n' "$*"; }
yel()   { printf '\033[33m%s\033[0m\n' "$*"; }
bad()   { red   "  FAIL: $*"; fail=1; }
warning() { yel "  WARN: $*"; warn=1; }
ok()    { grn  "  ok:   $*"; }
hdr()   { printf '\n== %s ==\n' "$*"; }

# git grep over tracked files in the working tree (respects uncommitted merge edits; skips untracked
# and binary files). Produces "path:count" lines for `-c`.
gg_counts() { git grep -cI "$MARKER" -- . 2>/dev/null; }

# Normalized "path\tcount" set for tracked, non-excluded, marker-bearing files.
current_counts() {
  gg_counts | grep -Ev "$EXCLUDE_RE" | sed 's/:\([0-9][0-9]*\)$/\t\1/' | sort
}

# ----------------------------------------------------------------------------------------------
# snapshot subcommand: regenerate the frozen per-file count table.
# ----------------------------------------------------------------------------------------------
if [ "${1:-}" = "snapshot" ]; then
  {
    echo "# @EUGO_CHANGE"
    echo "# .eugo/eugo_change_snapshot.txt — frozen per-file @EUGO_CHANGE counts, checked by"
    echo "# .eugo/sync_audit.sh. Regenerate with: bash .eugo/sync_audit.sh snapshot"
    echo "# Wholly-Eugo-owned paths (CLAUDE.md, .claude/, .eugo/, eugo_wrapper.cmake) are excluded:"
    echo "# they never exist upstream and cannot drift during a merge."
    echo "# Format: <path>\t<count>"
    current_counts
  } > "$SNAPSHOT_FILE"
  grn "Wrote $SNAPSHOT_FILE ($(current_counts | wc -l | tr -d ' ') tracked files)."
  exit 0
fi

# ----------------------------------------------------------------------------------------------
# Check 1: annotation-count drift vs the snapshot.
# ----------------------------------------------------------------------------------------------
check_drift() {
  hdr "Annotation-count drift vs $SNAPSHOT_FILE"
  if [ ! -f "$SNAPSHOT_FILE" ]; then
    warning "$SNAPSHOT_FILE missing — run: bash .eugo/sync_audit.sh snapshot"
    return
  fi
  local cur exp
  cur="$(current_counts)"
  exp="$(grep -v '^#' "$SNAPSHOT_FILE" | sed '/^[[:space:]]*$/d' | sort)"
  if [ "$cur" = "$exp" ]; then
    ok "counts match snapshot ($(printf '%s\n' "$cur" | sed '/^$/d' | wc -l | tr -d ' ') files)"
  else
    bad "counts drifted from snapshot. If intentional: bash .eugo/sync_audit.sh snapshot. Diff:"
    diff <(printf '%s\n' "$exp") <(printf '%s\n' "$cur") | sed 's/^/      /'
  fi
}

# ----------------------------------------------------------------------------------------------
# Check 2: @begin / @end balance, per file.
# ----------------------------------------------------------------------------------------------
check_balance() {
  hdr "@EUGO_CHANGE: @begin / @end balance"
  # Exclude wholly-owned docs (they carry illustrative @begin/@end in prose, not real code blocks).
  local any=0 f b e
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    b="$(grep -c "$MARKER: @begin" "$f" 2>/dev/null || echo 0)"
    e="$(grep -c "$MARKER: @end"   "$f" 2>/dev/null || echo 0)"
    if [ "$b" != "$e" ]; then
      bad "$f: @begin=$b @end=$e (unbalanced)"
      any=1
    fi
  done < <(git grep -lI "$MARKER: @begin" -- . 2>/dev/null | grep -Ev "$EXCLUDE_RE")
  [ "$any" = 0 ] && ok "every @begin has a matching @end"
}

# ----------------------------------------------------------------------------------------------
# Check 3: CUDA-only invariant — AMD/ROCm/HIP tokens only on commented lines.
# ----------------------------------------------------------------------------------------------
check_cuda_only() {
  hdr "CUDA-only invariant (AMD/ROCm/HIP tokens must be commented out)"
  local hits any=0
  # Scan built/shared build files only. Exclude: our docs (name the tokens in prose); the vendored
  # third_party/amd tree (sits on disk untouched, never wired into the CUDA-only build — CLAUDE.md's
  # "may sit on disk" carve-out); test fixtures (embedded AMD C in .py strings); the posterity
  # snapshots (deliberate commented AMD-registration references).
  hits="$(git grep -nE "$AMD_TOKENS" -- . \
            ':(exclude).eugo/*' ':(exclude).claude/*' ':(exclude)*.md' \
            ':(exclude)third_party/amd/*' ':(exclude)python/test/*' \
            ':(exclude)bin/__eugo_version_for_posterity_*' 2>/dev/null || true)"
  if [ -z "$hits" ]; then
    ok "no AMD/ROCm/HIP tokens present in built files"
    return
  fi
  # Whether a token-bearing line is "commented" (safe) is language-dependent: in C/C++/CUDA a leading
  # '#' is a PREPROCESSOR directive (active), NOT a comment — only //, /* and * continuations are.
  # In CMake/Python/shell/TOML a leading '#' IS a comment. Pick the comment regex by file extension.
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    local path="${line%%:*}"
    local content="${line#*:}"; content="${content#*:}"   # strip "path:lineno:"
    local cre
    case "$path" in
      *.c|*.cc|*.cpp|*.cxx|*.h|*.hh|*.hpp|*.hxx|*.cu|*.cuh|*.inc) cre='^[[:space:]]*(//|/\*|\*)' ;;
      *)                                                          cre='^[[:space:]]*#' ;;
    esac
    if ! printf '%s' "$content" | grep -qE "$cre"; then
      bad "ACTIVE AMD token: $line"
      any=1
    fi
  done < <(printf '%s\n' "$hits")
  [ "$any" = 0 ] && ok "all AMD/ROCm/HIP token occurrences are commented out"
}

# ----------------------------------------------------------------------------------------------
# Check 3b: AMD-named SOURCES / dialect subdirs must not be listed uncommented in a compiled CMake
# source list. check_cuda_only catches AMD *link tokens* + __HIP_PLATFORM_AMD__; this catches the other
# class — an AMD .cpp actually compiled, or add_subdirectory into an AMD dialect (the HipRuntime.cpp /
# ProtonAMDGPUToLLVM class of CUDA-only leak). Commented lines start with # and are skipped. Vendored
# third_party/amd (on-disk-only) + bin are excluded.
# ----------------------------------------------------------------------------------------------
check_amd_sources() {
  hdr "AMD-named sources/subdirs must not be in a compiled CMake list"
  local hits
  hits="$(git grep -nE '^[[:space:]]*((GPU/)?(Hip|Hsa|Roctracer|Rocprof)[A-Za-z]*\.(cpp|cc|cu)|add_subdirectory\([^)]*(AMDGPU|ROCDL))' \
            -- '*CMakeLists.txt' ':(exclude)third_party/amd/*' ':(exclude)bin/*' 2>/dev/null || true)"
  if [ -n "$hits" ]; then
    bad "ACTIVE AMD-named source(s)/subdir(s) in a compiled CMake list (comment out + tag @EUGO_CHANGE):"
    printf '%s\n' "$hits" | sed 's/^/      /'
  else
    ok "no active AMD-named sources/subdirs in compiled CMake lists"
  fi
}

# ----------------------------------------------------------------------------------------------
# Check 4: the four non-negotiable build-flag overrides in CMakeLists.txt (see upstream_sync_plan §2.1).
# ----------------------------------------------------------------------------------------------
check_build_flags() {
  hdr "Build-flag policy (CMakeLists.txt)"
  local cml="CMakeLists.txt"
  # (1) exceptions + RTTI propagate
  if git grep -qE 'set\(TRITON_DISABLE_EH_RTTI_FLAGS[[:space:]]+""\)' -- "$cml"; then
    ok "(1) TRITON_DISABLE_EH_RTTI_FLAGS forced empty (EH+RTTI propagate)"
  else
    bad "(1) TRITON_DISABLE_EH_RTTI_FLAGS is not forced empty"
  fi
  # (2) no ACTIVE -fvisibility=hidden
  local vis
  vis="$(git grep -nE 'fvisibility=hidden' -- "$cml" 2>/dev/null || true)"
  if [ -z "$vis" ]; then
    ok "(2) no -fvisibility=hidden present"
  elif printf '%s\n' "$vis" | grep -qvE ':[[:space:]]*(#|`)'; then
    bad "(2) ACTIVE -fvisibility=hidden line: $(printf '%s' "$vis" | grep -vE ':[[:space:]]*(#|`)' | head -1)"
  else
    ok "(2) -fvisibility=hidden present only on commented/quoted lines"
  fi
  # (3) -Wno-error present (defensive drop of -Werror)
  if git grep -q -- '-Wno-error' "$cml"; then
    ok "(3) -Wno-error present"
  else
    bad "(3) -Wno-error missing from CMakeLists.txt"
  fi
  # (4) TRITON_EXT_ENABLED default OFF
  if git grep -qE 'option\(TRITON_EXT_ENABLED.*OFF\)' -- "$cml"; then
    ok "(4) TRITON_EXT_ENABLED option default OFF"
  else
    bad "(4) TRITON_EXT_ENABLED default is not OFF (never set it ON)"
  fi
}

# ----------------------------------------------------------------------------------------------
# Check 5: legacy marker forms should be normalized.
# ----------------------------------------------------------------------------------------------
check_legacy_markers() {
  hdr "Legacy @EUGO_CHANGE marker forms"
  # Exclude wholly-owned docs (they describe/illustrate the legacy form in prose).
  local hits
  hits="$(git grep -nE '===[[:space:]]*@(begin|end)|@(begin|end):.*===' -- . 2>/dev/null \
            | grep -Ev "$EXCLUDE_RE" || true)"
  if [ -z "$hits" ]; then
    ok "no legacy '# === @begin ... ===' forms"
  else
    warning "legacy marker forms found — normalize to '# $MARKER: @begin/@end' when you touch them:"
    printf '%s\n' "$hits" | sed 's/^/      /'
  fi
}

# ----------------------------------------------------------------------------------------------
# Check 6: file presence + eugo_wrapper include-last.
# ----------------------------------------------------------------------------------------------
check_presence() {
  hdr "Required files present"
  local f
  # NOTE: upstream removed cmake/llvm-hash.txt in the "Track each LLVM build separately" restructure
  # (replaced by cmake/llvm-info.json + cmake/llvm-build-info.json). See eugo-llvm-bump.
  for f in eugo_wrapper.cmake .eugo/eugo_pip3_install.sh CLAUDE.md cmake/llvm-info.json \
           .eugo/upstream_sync_plan.md; do
    if [ -e "$f" ]; then ok "$f"; else bad "missing: $f"; fi
  done
  if ls bin/__eugo_version_for_posterity_* >/dev/null 2>&1; then
    ok "bin/__eugo_version_for_posterity_* posterity snapshots present"
  else
    warning "no bin/__eugo_version_for_posterity_* snapshots (deliberate ones may have been removed)"
  fi
  if git grep -q 'include(eugo_wrapper.cmake)' -- CMakeLists.txt; then
    ok "eugo_wrapper.cmake is include()-d from CMakeLists.txt"
  else
    bad "CMakeLists.txt does not include(eugo_wrapper.cmake) — wheel layout will be wrong"
  fi
}

# ----------------------------------------------------------------------------------------------
# Check 7: dynamic-version regex still resolves against setup.py.
# ----------------------------------------------------------------------------------------------
check_version_regex() {
  hdr "Dynamic version regex (pyproject.toml -> setup.py)"
  if [ ! -f setup.py ]; then
    bad "setup.py missing — the pyproject.toml dynamic-version provider will fail at build time"
    return
  fi
  if git grep -qE '^TRITON_VERSION = "[0-9.]+"' -- setup.py; then
    ok "setup.py has a TRITON_VERSION = \"X.Y.Z\" line the regex can capture"
  else
    bad "no 'TRITON_VERSION = \"X.Y.Z\"' line in setup.py — dynamic version will not resolve"
  fi
}

# verify subcommand: drift check only.
if [ "${1:-}" = "verify" ]; then
  check_drift
  echo
  [ "$fail" = 0 ] && { grn "verify: clean"; exit 0; } || { red "verify: FAILED"; exit 1; }
fi

# Full run.
echo "Eugo triton sync audit (read-only) — $REPO_ROOT"
check_drift
check_balance
check_cuda_only
check_amd_sources
check_build_flags
check_legacy_markers
check_presence
check_version_regex

echo
if [ "$fail" != 0 ]; then
  red "AUDIT FAILED — fix the FAILs above before staging/committing."
  exit 1
elif [ "$warn" != 0 ]; then
  yel "AUDIT PASSED with warnings."
  exit 0
else
  grn "AUDIT PASSED — clean."
  exit 0
fi
