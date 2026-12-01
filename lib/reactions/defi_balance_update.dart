import "package:cake_wallet/core/everstake/ethereum_pool.dart";
import "package:cake_wallet/core/morpho/morpho_vault.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/defi_balance_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/sync_status.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:mobx/mobx.dart";

ReactionDisposer? _defiBalanceUpdateReaction;

void startDefiBalanceUpdate(AppStore appStore, DefiBalanceStore defiBalanceStore) {
  if (_defiBalanceUpdateReaction != null) {
    return;
  }

  WalletBase? positionsWallet;
  var latestUpdate = 0;
  var appliedUpdate = 0;

  Future<void> update() async {
    final current = ++latestUpdate;
    final wallet = appStore.wallet;
    final defiWallet = wallet != null && supportsDefi(wallet) ? wallet : null;
    if (defiWallet != positionsWallet) {
      positionsWallet = defiWallet;
      appliedUpdate = current;
      defiBalanceStore.setPositions(const []);
    }
    // no node client until the wallet connects
    if (defiWallet == null || evm!.getWeb3Client(defiWallet) == null) {
      return;
    }

    final address = defiWallet.walletAddresses.address;
    final positions = await Future.wait([
      _optional(getIt.get<EverstakeEthereumPool>(param1: defiWallet).positionOf(address)),
      _optional(getIt.get<MorphoVault>(param1: defiWallet).positionOf(address)),
    ]);
    // responses can arrive out of order
    if (current < appliedUpdate) {
      return;
    }
    appliedUpdate = current;
    // drop failed reads: the previous value could count a withdrawal twice
    defiBalanceStore.setPositions(positions.whereType<Money>().toList());
  }

  _defiBalanceUpdateReaction = reaction(
    (_) => (
      appStore.wallet,
      appStore.wallet?.chainId,
      appStore.wallet?.syncStatus is SyncedSyncStatus,
      // replaced on every balance poll: positions refresh with the wallet's balances
      appStore.wallet?.balance[CryptoCurrency.eth],
    ),
    (_) => update(),
    fireImmediately: true,
  );
}

Future<T?> _optional<T>(Future<T> request) async {
  try {
    return await request;
  } catch (error) {
    printV("Optional DeFi position read failed: $error");
    return null;
  }
}
