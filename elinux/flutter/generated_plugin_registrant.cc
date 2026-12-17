//
//  Generated file. Do not edit.
//

// clang-format off

#include "generated_plugin_registrant.h"

#include <sailfish_secrets/sailfish_secrets_plugin.h>
#include <flutter_daemon/flutter_daemon_plugin.h>

void RegisterPlugins(flutter::PluginRegistry* registry) {
  SailfishSecretsPluginRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("SailfishSecretsPlugin"));
  FlutterDaemonPluginRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("FlutterDaemonPlugin"));
}
