include_directories(${CMAKE_CURRENT_SOURCE_DIR}/include)
include_directories(${CMAKE_CURRENT_BINARY_DIR}/include)
add_subdirectory(include)
add_subdirectory(lib)
if(TRITON_BUILD_PYTHON_MODULE)
  # @EUGO_CHANGE: @begin - no AMD support (CUDA-only fork): drop ProtonAMDGPUToLLVM from the plugin
  # LINK_LIBS (its dialect lib isn't built — see lib/ProtonGPUToLLVM/CMakeLists.txt). Upstream's line
  # (commented, not deleted, so the next merge re-conflicts here):
  # add_triton_plugin(TritonProton ${CMAKE_CURRENT_SOURCE_DIR}/triton_proton.cc LINK_LIBS ProtonToProtonGPU ProtonGPUToLLVM ProtonAMDGPUToLLVM ProtonNVIDIAGPUToLLVM ProtonAnalysis)
  add_triton_plugin(TritonProton ${CMAKE_CURRENT_SOURCE_DIR}/triton_proton.cc LINK_LIBS ProtonToProtonGPU ProtonGPUToLLVM ProtonNVIDIAGPUToLLVM ProtonAnalysis)
  # @EUGO_CHANGE: @end
  target_link_libraries(TritonProton PRIVATE Python3::Module nanobind-static)
endif()
