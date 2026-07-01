add_proton_library(ProtonDriver
  Device.cpp
  GPU/CudaApi.cpp
  GPU/CuptiApi.cpp
  # @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): exclude the AMD/HIP/HSA driver sources from
  # compilation (commented, not deleted, so the next merge re-conflicts here). Nothing compiled
  # references them after the Backend.cpp / Session.cpp / Runtime CMakeLists neutering (HipRuntime.cpp,
  # which used hip::*, is also excluded). See .eugo/upstream_sync_plan.md §2.4.
  # GPU/HipApi.cpp
  # GPU/HsaApi.cpp
  # @EUGO_CHANGE: @end
  GPU/NvtxApi.cpp
  # @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): exclude the ROCtracer/Rocprof driver sources.
  # GPU/RoctracerApi.cpp
  # GPU/RocprofApi.cpp
  # @EUGO_CHANGE: @end
)
