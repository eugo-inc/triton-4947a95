// @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork). Upstream's current header is kept below
// commented-out (not deleted) so it's never built and the next upstream edit re-conflicts here.
// See .eugo/upstream_sync_plan.md §2.3.
// #ifndef TRITON_THIRD_PARTY_AMD_INCLUDE_TRITONAMDGPUTOLLVM_PASSES_H_
// #define TRITON_THIRD_PARTY_AMD_INCLUDE_TRITONAMDGPUTOLLVM_PASSES_H_
// 
// #include "mlir/Conversion/LLVMCommon/TypeConverter.h"
// #include "mlir/Dialect/LLVMIR/LLVMDialect.h"
// #include "mlir/Pass/Pass.h"
// #include "mlir/Transforms/DialectConversion.h"
// #include "llvm/IR/Function.h"
// 
// #include <memory>
// 
// namespace mlir {
// 
// class ModuleOp;
// template <typename T> class OperationPass;
// 
// } // namespace mlir
// 
// namespace mlir::triton {
// 
// #define GEN_PASS_DECL
// #include "TritonAMDGPUToLLVM/Passes.h.inc"
// 
// } // namespace mlir::triton
// 
// namespace mlir::triton::AMD {
// 
// std::unique_ptr<OperationPass<ModuleOp>>
// createConvertWarpPipelinePass(StringRef gfxArch);
// std::unique_ptr<OperationPass<ModuleOp>>
// createTritonAMDGPUConvertWarpSpecializeToLLVMPass(StringRef gfxArch);
// void runScalarizePackedFOpsPass(llvm::Function &F);
// 
// } // namespace mlir::triton::AMD
// 
// namespace mlir::triton {
// 
// std::unique_ptr<OperationPass<ModuleOp>>
// createConvertTritonAMDGPUToLLVMPass(StringRef gfxArch, bool ftz);
// std::unique_ptr<OperationPass<ModuleOp>>
// createConvertBuiltinFuncToLLVMPass(StringRef gfxArch, bool ftz);
// 
// std::unique_ptr<OperationPass<ModuleOp>>
// createAllocateAMDGPUSharedMemoryPass(StringRef arch);
// 
// #define GEN_PASS_REGISTRATION
// #include "TritonAMDGPUToLLVM/Passes.h.inc"
// 
// } // namespace mlir::triton
// 
// #endif // TRITON_THIRD_PARTY_AMD_INCLUDE_TRITONAMDGPUTOLLVM_PASSES_H_
// @EUGO_CHANGE: @end - no AMD support
