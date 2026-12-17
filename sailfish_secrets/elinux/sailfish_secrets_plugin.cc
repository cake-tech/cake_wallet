#include "include/sailfish_secrets/sailfish_secrets_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar.h>
#include <flutter/standard_method_codec.h>

#include <Secrets/collectionnamesrequest.h>
#include <Secrets/createcollectionrequest.h>
#include <Secrets/deletecollectionrequest.h>
#include <Secrets/deletesecretrequest.h>
#include <Secrets/findsecretsrequest.h>
#include <Secrets/result.h>
#include <Secrets/secret.h>
#include <Secrets/secretmanager.h>
#include <Secrets/storedsecretrequest.h>
#include <Secrets/storesecretrequest.h>

#include <QtCore/QCoreApplication>
#include <QtCore/QEventLoop>
#include <QtCore/QTimer>

#include <map>
#include <mutex>
#include <string>
#include <variant>

namespace {

using namespace Sailfish::Secrets;

const QString kPlugin = QStringLiteral("org.sailfishos.secrets.plugin.encryptedstorage.sqlcipher");
const QString kCollection = QStringLiteral("com0cakewallet0app");
const QString kFilterField = QStringLiteral("cake_wallet");
const QString kFilterValue = QStringLiteral("1");

std::mutex g_mu;

QCoreApplication* EnsureQt() {
  if (QCoreApplication::instance() == nullptr) {
    static int argc = 1;
    static char name[] = "cake_wallet";
    static char* argv[] = {name, nullptr};
    new QCoreApplication(argc, argv);
  }
  return QCoreApplication::instance();
}

SecretManager& Manager() {
  EnsureQt();
  static SecretManager manager;
  return manager;
}

void WaitUntilReady(QString* error) {
  SecretManager& manager = Manager();
  if (manager.isInitialized()) return;
  QEventLoop loop;
  QTimer timer;
  timer.setSingleShot(true);
  QObject::connect(&manager, &SecretManager::isInitializedChanged, &loop, &QEventLoop::quit);
  QObject::connect(&timer, &QTimer::timeout, &loop, &QEventLoop::quit);
  timer.start(5000);
  loop.exec();
  if (!manager.isInitialized() && error != nullptr && error->isEmpty()) {
    *error = QStringLiteral("Sailfish secrets daemon did not initialize");
  }
}

std::string Describe(const Result& result) {
  return QStringLiteral("%1 (%2)")
      .arg(result.errorMessage())
      .arg(static_cast<int>(result.errorCode()))
      .toStdString();
}

bool IsMissing(const Result& result) {
  if (result.code() == Result::Succeeded) return false;
  const QString message = result.errorMessage();
  if (result.errorCode() == Result::InvalidSecretError &&
      message.contains(QLatin1String("No such secret"))) {
    return true;
  }
  if (result.errorCode() == Result::InvalidCollectionError &&
      message.contains(QLatin1String("No collection"))) {
    return true;
  }
  return false;
}

bool CollectionExists(QString* error) {
  WaitUntilReady(error);
  if (error != nullptr && !error->isEmpty()) return false;
  CollectionNamesRequest request;
  request.setManager(&Manager());
  request.setStoragePluginName(kPlugin);
  request.startRequest();
  request.waitForFinished();
  if (request.result().code() != Result::Succeeded) {
    if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
    return false;
  }
  return request.collectionNames().contains(kCollection);
}

bool EnsureCollection(QString* error) {
  if (CollectionExists(error)) return true;
  if (error != nullptr && !error->isEmpty()) return false;
  CreateCollectionRequest request;
  request.setManager(&Manager());
  request.setCollectionName(kCollection);
  request.setCollectionLockType(CreateCollectionRequest::DeviceLock);
  request.setDeviceLockUnlockSemantic(SecretManager::DeviceLockKeepUnlocked);
  request.setAccessControlMode(SecretManager::OwnerOnlyMode);
  request.setUserInteractionMode(SecretManager::SystemInteraction);
  request.setStoragePluginName(kPlugin);
  request.setEncryptionPluginName(kPlugin);
  request.startRequest();
  request.waitForFinished();
  if (request.result().code() == Result::Succeeded ||
      request.result().errorCode() == Result::CollectionAlreadyExistsError) {
    return true;
  }
  if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
  return false;
}

Secret::Identifier IdentifierFor(const QString& key) {
  return Secret::Identifier(key, kCollection, kPlugin);
}

bool ReadSecret(const QString& key, QString* value, bool* missing, QString* error) {
  *missing = false;
  if (!CollectionExists(error)) {
    if (error != nullptr && error->isEmpty()) *missing = true;
    return error == nullptr || error->isEmpty();
  }
  StoredSecretRequest request;
  request.setManager(&Manager());
  request.setUserInteractionMode(SecretManager::SystemInteraction);
  request.setIdentifier(IdentifierFor(key));
  request.startRequest();
  request.waitForFinished();
  if (request.result().code() == Result::Succeeded) {
    *value = QString::fromUtf8(request.secret().data());
    return true;
  }
  if (IsMissing(request.result())) {
    *missing = true;
    return true;
  }
  if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
  return false;
}

bool DeleteSecret(const QString& key, QString* error) {
  if (!CollectionExists(error)) {
    return error == nullptr || error->isEmpty();
  }
  DeleteSecretRequest request;
  request.setManager(&Manager());
  request.setUserInteractionMode(SecretManager::SystemInteraction);
  request.setIdentifier(IdentifierFor(key));
  request.startRequest();
  request.waitForFinished();
  if (request.result().code() == Result::Succeeded || IsMissing(request.result())) {
    return true;
  }
  if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
  return false;
}

bool WriteSecret(const QString& key, const QString& value, QString* error) {
  if (!EnsureCollection(error)) return false;
  Secret secret(IdentifierFor(key));
  secret.setType(Secret::TypeBlob);
  secret.setData(value.toUtf8());
  secret.setFilterData(kFilterField, kFilterValue);
  StoreSecretRequest request;
  request.setManager(&Manager());
  request.setSecretStorageType(StoreSecretRequest::CollectionSecret);
  request.setUserInteractionMode(SecretManager::SystemInteraction);
  request.setSecret(secret);
  request.startRequest();
  request.waitForFinished();
  if (request.result().code() == Result::Succeeded) return true;
  if (request.result().errorCode() != Result::SecretAlreadyExistsError &&
      request.result().errorCode() != Result::DatabaseQueryError) {
    if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
    return false;
  }
  if (!DeleteSecret(key, error)) return false;
  StoreSecretRequest retry;
  retry.setManager(&Manager());
  retry.setSecretStorageType(StoreSecretRequest::CollectionSecret);
  retry.setUserInteractionMode(SecretManager::SystemInteraction);
  retry.setSecret(secret);
  retry.startRequest();
  retry.waitForFinished();
  if (retry.result().code() == Result::Succeeded) return true;
  if (error != nullptr) *error = QString::fromStdString(Describe(retry.result()));
  return false;
}

bool ReadAllSecrets(flutter::EncodableMap* out, QString* error) {
  if (!CollectionExists(error)) {
    return error == nullptr || error->isEmpty();
  }
  Secret::FilterData filter;
  filter.insert(kFilterField, kFilterValue);
  FindSecretsRequest request;
  request.setManager(&Manager());
  request.setCollectionName(kCollection);
  request.setStoragePluginName(kPlugin);
  request.setFilter(filter);
  request.setFilterOperator(SecretManager::OperatorAnd);
  request.setUserInteractionMode(SecretManager::SystemInteraction);
  request.startRequest();
  request.waitForFinished();
  if (IsMissing(request.result())) return true;
  if (request.result().code() != Result::Succeeded) {
    if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
    return false;
  }
  for (const Secret::Identifier& ident : request.identifiers()) {
    QString value;
    bool missing = false;
    if (!ReadSecret(ident.name(), &value, &missing, error)) return false;
    if (missing) continue;
    (*out)[flutter::EncodableValue(ident.name().toStdString())] =
        flutter::EncodableValue(value.toStdString());
  }
  return true;
}

bool DeleteCollection(QString* error) {
  if (!CollectionExists(error)) {
    return error == nullptr || error->isEmpty();
  }
  DeleteCollectionRequest request;
  request.setManager(&Manager());
  request.setCollectionName(kCollection);
  request.setStoragePluginName(kPlugin);
  request.setUserInteractionMode(SecretManager::SystemInteraction);
  request.startRequest();
  request.waitForFinished();
  if (request.result().code() == Result::Succeeded || IsMissing(request.result())) {
    return true;
  }
  if (error != nullptr) *error = QString::fromStdString(Describe(request.result()));
  return false;
}

std::string ArgString(const flutter::EncodableMap& map, const char* key) {
  const auto it = map.find(flutter::EncodableValue(std::string(key)));
  if (it == map.end()) return std::string();
  if (const auto* value = std::get_if<std::string>(&it->second)) return *value;
  return std::string();
}

const flutter::EncodableMap* ArgsMap(const flutter::MethodCall<flutter::EncodableValue>& call) {
  const flutter::EncodableValue* args = call.arguments();
  if (args == nullptr) return nullptr;
  return std::get_if<flutter::EncodableMap>(args);
}

void Fail(std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
          const QString& error) {
  result->Error("sailfish_secrets", error.toStdString());
}

class SailfishSecretsPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrar* registrar);

 private:
  void HandleMethodCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
};

void SailfishSecretsPlugin::RegisterWithRegistrar(flutter::PluginRegistrar* registrar) {
  auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      registrar->messenger(), "cake_wallet/sailfish_secrets",
      &flutter::StandardMethodCodec::GetInstance());
  auto plugin = std::make_unique<SailfishSecretsPlugin>();
  channel->SetMethodCallHandler([plugin_pointer = plugin.get()](const auto& call, auto result) {
    plugin_pointer->HandleMethodCall(call, std::move(result));
  });
  registrar->AddPlugin(std::move(plugin));
}

void SailfishSecretsPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  std::lock_guard<std::mutex> lock(g_mu);
  const std::string& method = call.method_name();
  QString error;
  if (method == "read") {
    const flutter::EncodableMap* args = ArgsMap(call);
    if (args == nullptr) {
      Fail(std::move(result), QStringLiteral("read expects a map"));
      return;
    }
    QString value;
    bool missing = false;
    if (!ReadSecret(QString::fromStdString(ArgString(*args, "key")), &value, &missing, &error)) {
      Fail(std::move(result), error);
      return;
    }
    if (missing) {
      result->Success();
      return;
    }
    result->Success(flutter::EncodableValue(value.toStdString()));
    return;
  }
  if (method == "write") {
    const flutter::EncodableMap* args = ArgsMap(call);
    if (args == nullptr) {
      Fail(std::move(result), QStringLiteral("write expects a map"));
      return;
    }
    if (!WriteSecret(QString::fromStdString(ArgString(*args, "key")),
                     QString::fromStdString(ArgString(*args, "value")), &error)) {
      Fail(std::move(result), error);
      return;
    }
    result->Success();
    return;
  }
  if (method == "delete") {
    const flutter::EncodableMap* args = ArgsMap(call);
    if (args == nullptr) {
      Fail(std::move(result), QStringLiteral("delete expects a map"));
      return;
    }
    if (!DeleteSecret(QString::fromStdString(ArgString(*args, "key")), &error)) {
      Fail(std::move(result), error);
      return;
    }
    result->Success();
    return;
  }
  if (method == "deleteAll") {
    if (!DeleteCollection(&error)) {
      Fail(std::move(result), error);
      return;
    }
    result->Success();
    return;
  }
  if (method == "readAll") {
    flutter::EncodableMap values;
    if (!ReadAllSecrets(&values, &error)) {
      Fail(std::move(result), error);
      return;
    }
    result->Success(flutter::EncodableValue(values));
    return;
  }
  result->NotImplemented();
}

}  // namespace

extern "C" void SailfishSecretsPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  SailfishSecretsPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrar>(registrar));
}
