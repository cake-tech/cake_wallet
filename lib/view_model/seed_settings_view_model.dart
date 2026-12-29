import 'package:cake_wallet/entities/seed_type.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:mobx/mobx.dart';

part 'seed_settings_view_model.g.dart';

class SeedSettingsViewModel = SeedSettingsViewModelBase with _$SeedSettingsViewModel;

abstract class SeedSettingsViewModelBase with Store {
  SeedSettingsViewModelBase(this._appStore);

  @computed
  MoneroSeedType get moneroSeedType => _appStore.settingsStore.moneroSeedType;

  @action
  void setMoneroSeedType(MoneroSeedType seedType) =>
      _appStore.settingsStore.moneroSeedType = seedType;

  @computed
  BitcoinSeedType get bitcoinSeedType => _appStore.settingsStore.bitcoinSeedType;

  @action
  void setBitcoinSeedType(BitcoinSeedType derivationType) =>
      _appStore.settingsStore.bitcoinSeedType = derivationType;

  @computed
  NanoSeedType get nanoSeedType => _appStore.settingsStore.nanoSeedType;

  @action
  void setNanoSeedType(NanoSeedType derivationType) =>
      _appStore.settingsStore.nanoSeedType = derivationType;

  @observable
  String? passphrase;

  @action
  void setPassphrase(String? passphrase) => this.passphrase = passphrase;

  final AppStore _appStore;
}
