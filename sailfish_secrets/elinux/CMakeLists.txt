cmake_minimum_required(VERSION 3.10)
set(PROJECT_NAME "sailfish_secrets")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "sailfish_secrets_plugin")

find_package(Qt5 REQUIRED COMPONENTS Core DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SAILFISH_SECRETS REQUIRED sailfishsecrets)

add_library(${PLUGIN_NAME} SHARED
  "sailfish_secrets_plugin.cc"
)
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_include_directories(${PLUGIN_NAME} PRIVATE
  ${SAILFISH_SECRETS_INCLUDE_DIRS})
target_compile_options(${PLUGIN_NAME} PRIVATE ${SAILFISH_SECRETS_CFLAGS_OTHER})
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  flutter_wrapper_plugin
  Qt5::Core
  Qt5::DBus
  ${SAILFISH_SECRETS_LIBRARIES})

set(sailfish_secrets_bundled_libraries
  ""
  PARENT_SCOPE
)
