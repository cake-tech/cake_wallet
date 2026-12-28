import "package:cake_wallet/store/settings_store.dart";
import "package:mobx/mobx.dart";

part "pegaroute_providers_view_model.g.dart";

class PegarouteProvidersViewModel = PegarouteProvidersViewModelBase
    with _$PegarouteProvidersViewModel;

abstract class PegarouteProvidersViewModelBase with Store {
  PegarouteProvidersViewModelBase(this._settingsStore);

  final SettingsStore _settingsStore;

  @computed
  Map<String, bool> get providerStates => _settingsStore.pegarouteProviderStates;

  @action
  void toggleProviderState(String providerName) {
    final currentState = providerStates[providerName] ?? true;
    _settingsStore.setPegarouteProviderState(providerName, !currentState);
  }
}
