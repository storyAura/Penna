# flutter_onnxruntime 1.9.0 falls back to a GitHub archive which returns 404.
# Prefer an installed SDK. Otherwise use the headers and binaries from the
# same Microsoft NuGet package for Flutter run, test and release builds.
if(DEFINED USE_SYSTEM_ONNXRUNTIME AND NOT USE_SYSTEM_ONNXRUNTIME)
  return()
endif()
if(WIN32)
  string(TOLOWER "${CMAKE_VS_PLATFORM_NAME}" ort_arch)
  if(NOT ort_arch MATCHES "^(x64|arm64)$")
    return()
  endif()
  set(ort_rid "win-${ort_arch}")
else()
  pkg_check_modules(PENNA_SYSTEM_ORT QUIET onnxruntime)
  if(PENNA_SYSTEM_ORT_FOUND)
    return()
  elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
    set(ort_rid linux-arm64)
  elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64)$")
    set(ort_rid linux-x64)
  else()
    return()
  endif()
endif()
find_library(ONNXRUNTIME_LIBRARY onnxruntime HINTS "${ONNXRUNTIME_ROOT_DIR}/lib")
find_path(ONNXRUNTIME_INCLUDE_DIR onnxruntime_cxx_api.h HINTS "${ONNXRUNTIME_ROOT_DIR}/include")
if(ONNXRUNTIME_LIBRARY AND ONNXRUNTIME_INCLUDE_DIR)
  return()
endif()

include(FetchContent)
FetchContent_Populate(penna_onnxruntime
  URL https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.32.0/microsoft.ml.onnxruntime.1.32.0.nupkg
  URL_HASH SHA512=7e3d8ff6ce68dace4cbf0c1d0e2085e1faf05d425e77580b875c1bd22802527a276ebbdfa07326005b5a8fd6ad8186c17e5710b44dc543acc6bffb3be45404b1
  DOWNLOAD_DIR "${CMAKE_CURRENT_LIST_DIR}/../dist/cache"
  DOWNLOAD_NAME microsoft.ml.onnxruntime.1.32.0.zip)
set(ort_native "${penna_onnxruntime_SOURCE_DIR}/runtimes/${ort_rid}/native")
set(ONNXRUNTIME_INCLUDE_DIR "${penna_onnxruntime_SOURCE_DIR}/build/native/include")
if(WIN32)
  set(ONNXRUNTIME_LIBRARY "${ort_native}/onnxruntime.lib")
  set(flutter_onnxruntime_bundled_libraries
    "${ort_native}/onnxruntime.dll" "${ort_native}/onnxruntime_providers_shared.dll")
else()
  # NuGet ships the unversioned filename. The ELF loader and the executable's
  # link step both resolve the SONAME recorded by the plugin.
  set(PENNA_BUNDLED_ORT "${CMAKE_CURRENT_BINARY_DIR}/onnxruntime/libonnxruntime.so.1")
  configure_file("${ort_native}/libonnxruntime.so" "${PENNA_BUNDLED_ORT}" COPYONLY)
  set(ONNXRUNTIME_LIBRARY "${PENNA_BUNDLED_ORT}")
endif()
