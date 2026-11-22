cmake_minimum_required(VERSION 3.25)

set(CMAKE_POLICY_DEFAULT_CMP0091 NEW)
set(CMAKE_POLICY_VERSION_MINIMUM 3.5)

file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/version.txt" ATG_RELEASE_VERSION LIMIT_COUNT 1)
project(AITaskGuard VERSION ${ATG_RELEASE_VERSION} LANGUAGES CXX)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/version.txt")

# Static C runtime: the plugin has to load on Bleack's Proton setup too, where the system's C++ runtime may be older
# than the one this was built against.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_compile_definitions(WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE)

# Shared between the mods, in the repo's deps folder (tools/fetch-red4ext-sdk.ps1 at the root).
set(RED4EXT_SDK_DIR "${CMAKE_SOURCE_DIR}/../../deps/RED4ext.SDK" CACHE PATH "Path to a RED4ext.SDK checkout")
if(NOT EXISTS "${RED4EXT_SDK_DIR}/CMakeLists.txt")
    message(FATAL_ERROR "RED4ext.SDK not found at ${RED4EXT_SDK_DIR}; run tools/fetch-red4ext-sdk.ps1 at the repo root")
endif()
set(RED4EXT_HEADER_ONLY ON CACHE BOOL "" FORCE)
add_subdirectory("${RED4EXT_SDK_DIR}" red4ext_sdk EXCLUDE_FROM_ALL)

add_library(AITaskGuard SHARED src/main.cpp)
# Test builds between releases share a number, so the log also says when each was built.
add_custom_target(AITaskGuardBuildTime
    COMMAND "${CMAKE_COMMAND}" "-DOUT=${CMAKE_BINARY_DIR}/generated/build_time.h" -P "${CMAKE_SOURCE_DIR}/tools/build_time.cmake"
    BYPRODUCTS "${CMAKE_BINARY_DIR}/generated/build_time.h"
    VERBATIM)
add_dependencies(AITaskGuard AITaskGuardBuildTime)
target_include_directories(AITaskGuard PRIVATE "${CMAKE_BINARY_DIR}/generated")
target_link_libraries(AITaskGuard PRIVATE RED4ext::SDK)
target_compile_definitions(AITaskGuard PRIVATE
    ATG_VERSION="${PROJECT_VERSION}"
    ATG_VERSION_MAJOR=${PROJECT_VERSION_MAJOR}
    ATG_VERSION_MINOR=${PROJECT_VERSION_MINOR}
    ATG_VERSION_PATCH=${PROJECT_VERSION_PATCH})
target_compile_options(AITaskGuard PRIVATE /W3 /utf-8 /permissive- /FIbuild_time.h)

install(TARGETS AITaskGuard RUNTIME DESTINATION "red4ext/plugins/AITaskGuard")
