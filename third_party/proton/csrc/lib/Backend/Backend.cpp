#include "Backend/Backend.h"
#include "Driver/GPU/CudaApi.h"
// @EUGO_CHANGE - no AMD support (CUDA-only): #include "Driver/GPU/HipApi.h"
#include "Profiler/Cupti/CuptiProfiler.h"
#include "Profiler/Instrumentation/InstrumentationProfiler.h"
// @EUGO_CHANGE: @begin - no AMD support (CUDA-only): AMD profiler headers (commented, not deleted)
// #include "Profiler/RocprofSDK/RocprofSDKProfiler.h"
// #include "Profiler/Roctracer/RoctracerProfiler.h"
// @EUGO_CHANGE: @end
#include "Runtime/CudaRuntime.h"
// @EUGO_CHANGE - no AMD support (CUDA-only): #include "Runtime/HipRuntime.h"
#include <vector>

namespace proton {

const std::vector<ProfilerRegistration> getProfilerRegistrations() {
  std::vector<ProfilerRegistration> registeredProfilers = {
      {"cupti", "cuda", []() { return &CuptiProfiler::instance(); }},
      // @EUGO_CHANGE: @begin - no AMD support (CUDA-only): drop the AMD profiler registrations
      // (commented, not deleted, so the next merge re-conflicts here).
      // {"rocprofiler", "hip", []() { return &RocprofSDKProfiler::instance(); }},
      // {"roctracer", {}, []() { return &RoctracerProfiler::instance(); }},
      // @EUGO_CHANGE: @end
      {"instrumentation",
       {},
       []() { return &InstrumentationProfiler::instance(); }},
  };
  for (const auto &backend : getBackendRegistrations()) {
    const auto &profiler = backend.getProfiler();
    if (profiler)
      registeredProfilers.push_back(*profiler);
  }
  return registeredProfilers;
}

const std::vector<DeviceRegistration> getDeviceRegistrations() {
  std::vector<DeviceRegistration> registeredDevices = {
      {"CUDA", DeviceType::CUDA,
       [](uint64_t index) { return cuda::getDevice(index); }},
      // @EUGO_CHANGE: @begin - no AMD support (CUDA-only): drop the HIP device registration.
      // {"HIP", DeviceType::HIP,
      //  [](uint64_t index) { return hip::getDevice(index); }},
      // @EUGO_CHANGE: @end
  };
  for (const auto &backend : getBackendRegistrations()) {
    const auto &device = backend.getDevice();
    if (device)
      registeredDevices.push_back(*device);
  }
  return registeredDevices;
}

const std::vector<RuntimeRegistration> getRuntimeRegistrations() {
  std::vector<RuntimeRegistration> registeredRuntimes = {
      {"CUDA", []() { return &CudaRuntime::instance(); }},
      // @EUGO_CHANGE - no AMD support (CUDA-only): drop the HIP runtime registration.
      // {"HIP", []() { return &HipRuntime::instance(); }},
  };
  for (const auto &backend : getBackendRegistrations()) {
    const auto &runtime = backend.getRuntime();
    if (runtime) {
      registeredRuntimes.push_back(*runtime);
    }
  }
  return registeredRuntimes;
}

const std::vector<std::string> getRegisteredProfilerNames() {
  const auto profilers = getProfilerRegistrations();
  std::vector<std::string> profilerNames(profilers.size());
  std::transform(
      profilers.begin(), profilers.end(), profilerNames.begin(),
      [](const ProfilerRegistration &entry) { return entry.getName(); });
  return profilerNames;
}

const std::optional<std::string>
getProfilerForTritonBackend(const std::string &tritonBackend) {
  const auto profilers = getProfilerRegistrations();
  auto itr = std::find_if(profilers.begin(), profilers.end(),
                          [&](const ProfilerRegistration &entry) {
                            return proton::toLower(tritonBackend) ==
                                   proton::toLower(
                                       entry.getTritonBackend().value_or(""));
                          });
  if (itr == profilers.end()) {
    return {};
  }
  return itr->getName();
}

} // namespace proton
