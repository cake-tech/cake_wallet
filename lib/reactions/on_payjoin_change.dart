import "package:cake_wallet/entities/payjoin/payjoin_server.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:mobx/mobx.dart";
import "package:shared_preferences/shared_preferences.dart";

void startPayjoinConfigReaction(
  AppStore appStore,
  SettingsStore settingsStore,
  SharedPreferences sharedPreferences,
) {
  void applyToCurrentWallet() {
    final wallet = appStore.wallet;
    if (!settingsStore.usePayjoin || wallet == null) {
      return;
    }
    PayjoinServer.applyMailroomConfig(wallet, sharedPreferences);
  }

  reaction<bool>((_) => settingsStore.usePayjoin, (_) => applyToCurrentWallet());
  // Wallet loading applies the list itself; a created or restored wallet
  // only gets it here.
  reaction((_) => appStore.wallet, (_) => applyToCurrentWallet());
}
