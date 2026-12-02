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
)

if(WIN32)
    add_executable(siig WIN32 ${SIIG_SOURCES})
else()
    add_executable(siig ${SIIG_SOURCES})
endif()

rexglue_setup_target(siig)
