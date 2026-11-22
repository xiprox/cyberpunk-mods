# Two tools for trying a headset-style clamp on recordings of the game, outside the game
# (record/areas/nightcoop-voice/log.md, 2026-11-07). They're no part of any mod.
cmake_minimum_required(VERSION 3.25)
set(CMAKE_POLICY_DEFAULT_CMP0091 NEW)
project(HeadsetClamp LANGUAGES CXX)

set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
add_compile_definitions(WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE _CRT_SECURE_NO_WARNINGS)

add_executable(record_game record_game.cpp)
target_link_libraries(record_game PRIVATE ole32 winmm user32)
target_compile_options(record_game PRIVATE /W4 /utf-8)

add_executable(headset_clamp headset_clamp.cpp)
target_compile_options(headset_clamp PRIVATE /W4 /utf-8)
