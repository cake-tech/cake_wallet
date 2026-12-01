import "package:cake_wallet/core/morpho/morpho_vault.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:mobx/mobx.dart";

part "defi_balance_store.g.dart";

class DefiBalanceStore = DefiBalanceStoreBase with _$DefiBalanceStore;

abstract class DefiBalanceStoreBase with Store {
  @observable
  List<Money> positions = const [];

  @action
  void setPositions(List<Money> value) => positions = value;

  // drop Morpho's redeemable USDC from the positions if its vault tokens are already counted
  Iterable<Money> uncountedPositions(Iterable<CryptoCurrency> countedWalletAssets) =>
      countedWalletAssets.any(MorphoVault.isShareToken)
      ? positions.where((position) => position.currency != MorphoVault.usdcToken)
      : positions;
}
