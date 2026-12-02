# Builds Media as shared Swift libraries for a system image (Buildroot and
# the like), where Swift modules live in the compiler's resource directory and
# programs link them like the system's own libraries.
#
# SwiftPM (Package.swift) stays the way to develop and test Media.
# SDL3Swift and Cacao are the installed ones, found where the compiler finds
# its own modules, or in search paths given in CMAKE_Swift_FLAGS; FFmpeg by
# pkg-config.

cmake_minimum_required(VERSION 3.22...4.2)

if(POLICY CMP0157)
  # Swift's new build model: modules are emitted on their own, in parallel.
  cmake_policy(SET CMP0157 NEW)
endif()

project(Media
  LANGUAGES Swift)

option(BUILD_SHARED_LIBS "Build shared libraries" ON)
option(MEDIA_BUILD_SDL "Build MediaSDL, over SDL3Swift" ON)
option(MEDIA_BUILD_AVFOUNDATION "Build CoreMedia, AVFoundation and AVKit, over Cacao, with MEDIA_BUILD_SDL" ON)

set(CMAKE_Swift_LANGUAGE_VERSION 6)

set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_Swift_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/swift)

list(APPEND CMAKE_MODULE_PATH ${PROJECT_SOURCE_DIR}/cmake/modules)
include(MediaSupport)

find_package(PkgConfig REQUIRED)

add_subdirectory(Sources)
