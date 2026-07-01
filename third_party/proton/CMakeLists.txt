project(Proton LANGUAGES CXX)

set(PROTON_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/csrc")
set(PROTON_COMMON_DIR "${CMAKE_CURRENT_SOURCE_DIR}/common")

# ============ Check for includes =============
if(NOT CUPTI_INCLUDE_DIR)
  message(FATAL_ERROR "CUPTI include directory not defined")
endif()
if(NOT ROCTRACER_INCLUDE_DIR)
  message(FATAL_ERROR "ROCTRACER include directory not defined")
endif()
if(NOT JSON_INCLUDE_DIR)
  message(FATAL_ERROR "JSON include directory not defined")
endif()

# ============ Dependencies =============
find_package(Python3 REQUIRED Interpreter Development.Module)
find_package(pybind11 CONFIG REQUIRED HINTS "${Python3_SITELIB}")

# ============ Define a GLOBAL property to store object-libraries ============
set_property(GLOBAL PROPERTY PROTON_LIBS "")

# ============ Define a function to create object libraries ============
function(add_proton_library name)
  add_library(${name} OBJECT ${ARGN})

  target_link_libraries(${name} PRIVATE Python3::Module pybind11::headers)

  # @EUGO_CHANGE: @begin - no AMD support: proton is CUDA-only. The only SYSTEM include here was the
  # ROCtracer (AMD) header dir; the ROCtracer source is disabled (see the Driver/Profiler files), so
  # nothing consumes it. Kept commented (not deleted) so an upstream edit surfaces a conflict next
  # sync. ROCTRACER_INCLUDE_DIR stays satisfied by the -DROCTRACER_INCLUDE_DIR=/tmp dummy in
  # .eugo/eugo_pip3_install.sh + the FATAL_ERROR guard above. See .eugo/upstream_sync_plan.md §2.4.
  # # Use system to skip warnings caused by legacy clang compilers
  # target_include_directories(${name}
  #   SYSTEM PRIVATE
  #     "${ROCTRACER_INCLUDE_DIR}"
  # )
  # @EUGO_CHANGE: @end

  target_include_directories(${name}
    PRIVATE
      "${CUPTI_INCLUDE_DIR}"
      "${JSON_INCLUDE_DIR}"
      "${PROTON_COMMON_DIR}/include"
      "${PROTON_SRC_DIR}/include"
  )

  # @EUGO_CHANGE: @begin - no AMD support: proton is CUDA-only; do not define the HIP/AMD platform
  # macro. CLAUDE.md's "CUDA-only invariant" check requires __HIP_PLATFORM_AMD__ commented/absent;
  # protomolecule triton __info.md §3.10. (Lost when upstream restructured proton into
  # add_proton_library(); re-applied. See .eugo/upstream_sync_plan.md §2.4.)
  # # If HIP is AMD-based
  # target_compile_definitions(${name} PRIVATE __HIP_PLATFORM_AMD__)
  # @EUGO_CHANGE: @end

  # Append this library name to the GLOBAL property "PROTON_LIBS"
  set_property(GLOBAL APPEND PROPERTY PROTON_LIBS ${name})
endfunction()

# ============ Add subdirectory with actual code that calls add_proton_library ============
add_subdirectory("${PROTON_COMMON_DIR}")
add_subdirectory("${PROTON_SRC_DIR}")

# ============ Add subdirectory with proton tests ============
add_subdirectory(test)

# ============ Possibly handle macOS specifics ============
if(APPLE)
  set(CMAKE_SHARED_LIBRARY_SUFFIX ".so")
  # Other platforms build with -flto, but we found that this adds significant overhead to our macos CI without providing a major benefit.
  set(PROTON_PYTHON_LDFLAGS "-undefined dynamic_lookup")
endif()

# ============ Collect all object libraries from property and build final shared lib ============
get_property(_proton_obj_libs GLOBAL PROPERTY PROTON_LIBS)

if(NOT _proton_obj_libs)
  message(WARNING "No object libraries were defined in 'PROTON_LIBS'!")
endif()

set(_proton_obj_sources "")
foreach(_lib IN LISTS _proton_obj_libs)
  list(APPEND _proton_obj_sources $<TARGET_OBJECTS:${_lib}>)
  message(STATUS "Collecting object files from ${_lib}")
endforeach()

add_library(proton SHARED ${_proton_obj_sources})

target_link_libraries(proton PRIVATE Python3::Module)
# Apply any macOS linker flags or extra link options
if(PROTON_PYTHON_LDFLAGS)
  target_link_options(proton PRIVATE ${PROTON_PYTHON_LDFLAGS})
endif()
