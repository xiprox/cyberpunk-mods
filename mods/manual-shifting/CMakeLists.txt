cmake_minimum_required(VERSION 3.25)

set(CMAKE_POLICY_DEFAULT_CMP0091 NEW)
set(CMAKE_POLICY_VERSION_MINIMUM 3.5)

file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/version.txt" MS_RELEASE_VERSION LIMIT_COUNT 1)
project(ManualShifting VERSION ${MS_RELEASE_VERSION} LANGUAGES CXX)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/version.txt")

# Static C runtime: the mod has to load on Bleack's Proton setup too, where the system's C++ runtime may be older than the
# one this was built against.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_compile_definitions(WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE)

# Shared between the mods, in the repo's deps folder (tools/fetch-red4ext-sdk.ps1 at the root).
set(RED4EXT_SDK_DIR "${CMAKE_SOURCE_DIR}/../../deps/RED4ext.SDK" CACHE PATH "Path to a RED4ext.SDK checkout")

# ---- the mod without the game, shared by the plugin and the test program
add_library(mshcore STATIC
    src/core/common.cpp
    src/core/settings.cpp
    src/core/tuning.cpp
    src/drive/model.cpp)
target_include_directories(mshcore PUBLIC src)
target_compile_options(mshcore PRIVATE /W4 /utf-8 /permissive-)

add_executable(shifting_test tools/shifting_test.cpp)
target_link_libraries(shifting_test PRIVATE mshcore)
target_compile_options(shifting_test PRIVATE /W3 /utf-8)

# ---- the plugin
if(EXISTS "${RED4EXT_SDK_DIR}/CMakeLists.txt")
    set(RED4EXT_HEADER_ONLY ON CACHE BOOL "" FORCE)
    add_subdirectory("${RED4EXT_SDK_DIR}" red4ext_sdk EXCLUDE_FROM_ALL)

    add_library(ManualShifting SHARED src/plugin/main.cpp src/plugin/keys.cpp src/game/patterns.cpp)
    # Test builds between releases share a number, so the log also says when each was built.
    add_custom_target(ManualShiftingBuildTime
        COMMAND "${CMAKE_COMMAND}" "-DOUT=${CMAKE_BINARY_DIR}/generated/build_time.h" -P "${CMAKE_SOURCE_DIR}/tools/build_time.cmake"
        BYPRODUCTS "${CMAKE_BINARY_DIR}/generated/build_time.h"
        VERBATIM)
    add_dependencies(ManualShifting ManualShiftingBuildTime)
    target_include_directories(ManualShifting PRIVATE src "${CMAKE_BINARY_DIR}/generated")
    target_link_libraries(ManualShifting PRIVATE mshcore RED4ext::SDK user32)
    target_compile_definitions(ManualShifting PRIVATE
        MS_VERSION="${PROJECT_VERSION}"
        MS_VERSION_MAJOR=${PROJECT_VERSION_MAJOR}
        MS_VERSION_MINOR=${PROJECT_VERSION_MINOR}
        MS_VERSION_PATCH=${PROJECT_VERSION_PATCH})
    # The SDK headers don't build cleanly at /W4.
    target_compile_options(ManualShifting PRIVATE /W3 /utf-8 /permissive-)

    install(TARGETS ManualShifting RUNTIME DESTINATION "red4ext/plugins/ManualShifting")
    install(DIRECTORY "${CMAKE_SOURCE_DIR}/game/scripts/" DESTINATION "red4ext/plugins/ManualShifting/scripts")
    install(DIRECTORY "${CMAKE_SOURCE_DIR}/game/cet/"
            DESTINATION "bin/x64/plugins/cyber_engine_tweaks/mods/ManualShifting")
else()
    message(WARNING "RED4ext.SDK not found at ${RED4EXT_SDK_DIR}; only the test program will be built.")
endif()
