import 'dart:io';

import 'package:cake_wallet/bitcoin/bitcoin.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:mobx/mobx.dart';
import 'package:path_provider/path_provider.dart';

part 'silent_payments_settings_view_model.g.dart';

class SilentPaymentsSettingsViewModel = SilentPaymentsSettingsViewModelBase
    with _$SilentPaymentsSettingsViewModel;

abstract class SilentPaymentsSettingsViewModelBase with Store {
  SilentPaymentsSettingsViewModelBase(this._settingsStore, this._wallet);

  final SettingsStore _settingsStore;
  final WalletBase _wallet;

  @computed
  bool get silentPaymentsCardDisplay => _settingsStore.silentPaymentsCardDisplay;

  @computed
  bool get silentPaymentsAlwaysScan => bitcoin!.getIsAlwaysScanningSP(_wallet);

  @computed
  bool get silentPaymentsRecoverReusedOutputs => _settingsStore.silentPaymentsRecoverReusedOutputs;

  @action
  void setSilentPaymentsCardDisplay(bool value) {
    _settingsStore.silentPaymentsCardDisplay = value;
  }

  @action
  void setSilentPaymentsAlwaysScan(bool value) {
    bitcoin!.setIsAlwaysScanningSP(_wallet, value);
    bitcoin!.setScanningActive(_wallet, value);
  }

  @action
  void setSilentPaymentsRecoverReusedOutputs(bool value) {
    _settingsStore.silentPaymentsRecoverReusedOutputs = value;
    bitcoin!.setRecoverReusedSilentPaymentOutputs(_wallet, enabled: value);
  }

  Future<String> getAbbreviatedLogs() async {
    final appSupportPath = (await getApplicationSupportDirectory()).path;
    final logsFile = File("$appSupportPath/logs/debug.log");
    if (!logsFile.existsSync()) {
      return "";
    }
    final logs = logsFile.readAsStringSync();

    // return last 10000 characters:
    return logs.substring(logs.length > 10000 ? logs.length - 10000 : 0);
  }
}
