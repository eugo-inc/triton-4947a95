add_triton_library(ProtonGPUToLLVM
    AllocateProtonSharedMemory.cpp
    PatternProtonGPUOpToLLVM.cpp
    Utility.cpp

    DEPENDS
    ProtonGPUConversionPassIncGen

    LINK_LIBS PUBLIC
    ProtonIR
    ProtonGPUIR
    ProtonAnalysis
)

add_subdirectory(ProtonNvidiaGPUToLLVM)
# @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): don't build the proton AMD GPU->LLVM dialect
# lib. Its sources #include third_party/amd backend headers and it LINK_LIBS TritonAMDGPUToLLVM, which is
# never wired in for CUDA-only (third_party/amd is not built) — so it dangles/fails. Also struck from the
# TritonProton plugin LINK_LIBS (../../CMakeLists.txt). (commented, not deleted). See upstream_sync_plan §2.4.
# add_subdirectory(ProtonAMDGPUToLLVM)
# @EUGO_CHANGE: @end
