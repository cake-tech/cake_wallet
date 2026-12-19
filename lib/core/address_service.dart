import "dart:async";

import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/receive_page_option.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:mobx/mobx.dart" as mobx;

class AddressService {
  AddressService({required SettingsStore settingsStore}) : _settingsStore = settingsStore;

  final SettingsStore _settingsStore;

  AutoGenerateSubaddressStatus get autoGenerateSubaddressStatus =>
      _settingsStore.autoGenerateSubaddressStatus;

  bool isAutoGenerateSubaddressEnabled(WalletBase wallet, ReceivePageOption type) =>
      wallet.walletAddresses.autoGeneratesAddresses(type) &&
      autoGenerateSubaddressStatus != AutoGenerateSubaddressStatus.disabled;

  Future<void> ensurePayjoinSession(WalletBase wallet, ReceivePageOption type) async {
    if (!wallet.hasPayjoinSupport || !_settingsStore.usePayjoin) {
      return;
    }

    try {
      await bitcoin!.ensurePayjoinSession(
        wallet,
        addressType: type,
        shouldSaveRecipientAddress: _settingsStore.shouldSaveRecipientAddress,
      );
    } catch (e) {
      printV("AddressService payjoin session failed: $e");
    }
  }

  Stream<void> payjoinEndpointChanges(WalletBase wallet) => wallet.hasPayjoinSupport
      ? _changesFrom(() => bitcoin!.getPayjoinEndpoint(wallet))
      : const Stream.empty();

  Stream<void> addressChanges(WalletBase wallet, ReceivePageOption type) =>
      _changesFrom(() => wallet.walletAddresses.addressFor(type));

  Stream<void> _changesFrom(String Function() read) {
    mobx.ReactionDisposer? disposer;
    late final StreamController<void> controller;
    controller = StreamController<void>(
      onListen: () => disposer = mobx.reaction<String>((_) => read(), (_) => controller.add(null)),
      onCancel: () => disposer?.call(),
    );
    return controller.stream;
  }
}
