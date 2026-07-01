set(LLVM_TARGET_DEFINITIONS Passes.td)
mlir_tablegen(Passes.h.inc -gen-pass-decls --name ProtonGPUToLLVM)
add_public_tablegen_target(ProtonGPUConversionPassIncGen)

add_subdirectory(ProtonNvidiaGPUToLLVM)
# @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): don't build the proton AMD GPU->LLVM dialect
# tablegen (pairs with the lib/ exclusion). (commented, not deleted). See .eugo/upstream_sync_plan.md §2.4.
# add_subdirectory(ProtonAMDGPUToLLVM)
# @EUGO_CHANGE: @end
