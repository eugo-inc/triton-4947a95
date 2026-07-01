add_proton_library(ProtonProfiler
  Profiler.cpp
  GPUProfiler.cpp
  Graph.cpp
  Cupti/CuptiPCSampling.cpp
  Cupti/CuptiProfiler.cpp
  # @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): exclude the ROCtracer/RocprofSDK profiler
  # sources from compilation (commented, not deleted, so the next merge re-conflicts here). Their
  # registrations are neutered in Backend.cpp. See .eugo/upstream_sync_plan.md §2.4.
  # RocTracer/RoctracerProfiler.cpp
  # RocprofSDK/RocprofSDKProfiler.cpp
  # @EUGO_CHANGE: @end
  Instrumentation/InstrumentationProfiler.cpp
  Instrumentation/Metadata.cpp
)
