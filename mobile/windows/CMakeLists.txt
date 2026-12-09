# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(mobile LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "mobile")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# The C++/WinRT headers that some Windows plugins use (flutter_inappwebview,
# local_auth) still include <experimental/coroutine>, which MSVC 14.52+ rejects
# with a hard error STL1011. Silence that deprecation for every target below,
# plugins included, so a new VS toolchain cannot break the build.
add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd4100)
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

# === libbox shim ===
# The Go C-shared shim is a gitignored build artifact. The runner is not linked
# against it: dart:ffi opens "libboxshim.dll" and Windows resolves that name
# from the directory of the executable, so the DLL is installed next to
# runner.exe (like libboxshim.dylib in the macOS and iOS bundles).
if(CMAKE_GENERATOR_PLATFORM STREQUAL "ARM64")
  set(SHIM_ARCH "arm64")
else()
  # Flutter builds Windows x64 unless -d windows-arm64 is requested.
  set(SHIM_ARCH "amd64")
endif()
set(SHIM_GO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../native/libbox_shim")
set(SHIM_DLL "${CMAKE_CURRENT_SOURCE_DIR}/../build/windows-${SHIM_ARCH}/libboxshim.dll")
set(HELPER_EXE "${CMAKE_CURRENT_SOURCE_DIR}/../build/windows-${SHIM_ARCH}/3setvpnhelper.exe")
set(WINTUN_DLL "${CMAKE_CURRENT_SOURCE_DIR}/../build/windows-${SHIM_ARCH}/wintun.dll")

# Rebuild when the DLL is missing or older than any Go source. build.sh needs
# bash (Git for Windows / MSYS2) and a mingw-w64 gcc on PATH.
set(SHIM_STALE FALSE)
if(NOT EXISTS "${SHIM_DLL}")
  set(SHIM_STALE TRUE)
else()
  file(GLOB_RECURSE SHIM_SOURCES
    "${SHIM_GO_DIR}/*.go"
    "${SHIM_GO_DIR}/winhelper/*.go"
    "${SHIM_GO_DIR}/go.mod")
  foreach(SHIM_SOURCE ${SHIM_SOURCES})
    if("${SHIM_SOURCE}" IS_NEWER_THAN "${SHIM_DLL}")
      set(SHIM_STALE TRUE)
    endif()
  endforeach()
endif()
if(SHIM_STALE)
  find_program(BASH_EXECUTABLE bash)
  if(BASH_EXECUTABLE)
    message(STATUS "Building libbox shim for Windows ${SHIM_ARCH}")
    execute_process(
      COMMAND "${BASH_EXECUTABLE}" "${SHIM_GO_DIR}/build.sh" windows "${SHIM_ARCH}"
      WORKING_DIRECTORY "${SHIM_GO_DIR}"
      RESULT_VARIABLE SHIM_RESULT
      OUTPUT_VARIABLE SHIM_OUTPUT
      ERROR_VARIABLE SHIM_ERROR
    )
    if(NOT SHIM_RESULT EQUAL 0)
      message(WARNING "libbox shim build failed: ${SHIM_OUTPUT}${SHIM_ERROR}")
    endif()
  else()
    message(WARNING "bash not found; run native/libbox_shim/build.sh windows ${SHIM_ARCH} to embed the libbox shim.")
  endif()
endif()

if(EXISTS "${SHIM_DLL}")
  install(FILES "${SHIM_DLL}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
else()
  # A missing shim only downgrades the ping to the TCP fallback, so it must not
  # fail the whole Windows build.
  message(WARNING "libboxshim.dll is missing: the app ships without the libbox shim and server ping falls back to TCP.")
endif()

# === Windows VPN helper ===
# The helper service creates the Wintun tunnel with administrator rights. It
# ships next to runner.exe together with the shim it loads and wintun.dll that
# sing-box needs. `native/libbox_shim/build.sh windows <arch>` builds the exe;
# `fetch_wintun.sh <arch>` downloads the pinned DLL.
if(EXISTS "${HELPER_EXE}")
  install(FILES "${HELPER_EXE}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
else()
  message(WARNING "3setvpnhelper.exe is missing: the app cannot create a VPN tunnel on Windows.")
endif()

if(EXISTS "${WINTUN_DLL}")
  install(FILES "${WINTUN_DLL}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
else()
  message(WARNING "wintun.dll is missing: run native/libbox_shim/fetch_wintun.sh ${SHIM_ARCH} or the helper cannot create a TUN adapter.")
endif()

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the hook/build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
