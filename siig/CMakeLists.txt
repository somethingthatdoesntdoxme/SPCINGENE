# siig - ReXGlue Recompiled Project
#
# SDK boilerplate lives in generated/rexglue.cmake.

cmake_minimum_required(VERSION 3.25)
project(siig LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

include(generated/rexglue.cmake)

# Sources
set(SIIG_SOURCES
    src/main.cpp
    src/save_hooks.cpp
    src/display.cpp
    src/overlay.cpp
)

if(WIN32)
    add_executable(siig WIN32 ${SIIG_SOURCES})
else()
    add_executable(siig ${SIIG_SOURCES})
endif()

rexglue_setup_target(siig)

if(NOT WIN32)
    find_package(X11 REQUIRED)
    target_link_libraries(siig PRIVATE X11::X11)
endif()
