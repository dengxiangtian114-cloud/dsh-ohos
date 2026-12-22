cmake_minimum_required(VERSION 3.5.0)
project(pipdraw)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

include_directories(${NATIVERENDER_ROOT_PATH})

set(CMAKE_CXX_STANDARD 17)

add_library(pipdraw SHARED napi_init.cpp)
target_link_libraries(pipdraw PUBLIC libace_napi.z.so libnative_window.so libhilog_ndk.z.so)
