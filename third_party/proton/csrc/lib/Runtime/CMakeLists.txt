add_proton_library(ProtonRuntime
  CudaRuntime.cpp
  # @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): exclude the HIP runtime source. HipRuntime.cpp
  # calls proton::hip::* (Driver/GPU/HipApi.h -> hip/hip_runtime_api.h), which is off the CUDA-only
  # include path, and HipApi.cpp is excluded — so it fails to compile/link. Backend.cpp already comments
  # out the {"HIP", HipRuntime::instance()} registration, so nothing built consumes it. (commented, not
  # deleted, so the next merge re-conflicts here). See .eugo/upstream_sync_plan.md §2.4.
  # HipRuntime.cpp
  # @EUGO_CHANGE: @end
)
