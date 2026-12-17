cmake_minimum_required(VERSION 3.15)
project(runner LANGUAGES CXX)

if(FLUTTER_TARGET_BACKEND_TYPE MATCHES "gbm")
  add_definitions(-DFLUTTER_TARGET_BACKEND_GBM)
elseif(FLUTTER_TARGET_BACKEND_TYPE MATCHES "eglstream")
  add_definitions(-DFLUTTER_TARGET_BACKEND_EGLSTREAM)
elseif(FLUTTER_TARGET_BACKEND_TYPE MATCHES "x11")
  add_definitions(-DFLUTTER_TARGET_BACKEND_X11)
else()
  add_definitions(-DFLUTTER_TARGET_BACKEND_WAYLAND)
endif()

add_executable(${BINARY_NAME}
  "flutter_window.cc"
  "main.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)
apply_standard_settings(${BINARY_NAME})
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
add_dependencies(${BINARY_NAME} flutter_assemble)

# flutter-elinux does not register Dart native assets, so sqlite3's
# @DefaultAsset lookup falls back to the process. Load the same amalgamation
# the sqlite3 hook compiles (pubspec user_defines: source + SQLITE_THREADSAFE=1)
# as a NEEDED library so sqlite3_initialize is visible to dlsym(RTLD_DEFAULT).
enable_language(C)
add_library(sqlite3_bundle SHARED
  "${CMAKE_SOURCE_DIR}/../scripts/sqlite/sqlite3.c"
)
target_compile_definitions(sqlite3_bundle PRIVATE SQLITE_THREADSAFE=1)
set_target_properties(sqlite3_bundle PROPERTIES OUTPUT_NAME sqlite3)
target_link_libraries(sqlite3_bundle PRIVATE m ${CMAKE_DL_LIBS})
target_link_libraries(${BINARY_NAME} PRIVATE
  "-Wl,--no-as-needed" sqlite3_bundle "-Wl,--as-needed")
