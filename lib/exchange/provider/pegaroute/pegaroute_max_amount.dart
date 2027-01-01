import "package:cake_wallet/evm/evm.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/coin_control_wallet.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/tron_token.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";

enum PegarouteMaxFamily { token, evmNative, utxoNative, none }

const _evmNativeCurrencies = {
  CryptoCurrency.eth,
  CryptoCurrency.bnb,
  CryptoCurrency.baseEth,
  CryptoCurrency.arbEth,
  CryptoCurrency.maticpoly,
  CryptoCurrency.robEth,
  CryptoCurrency.avaxc,
};

const _utxoNativeCurrencies = {
  CryptoCurrency.btc,
  CryptoCurrency.ltc,
  CryptoCurrency.bch,
  CryptoCurrency.doge,
};

const _tokenChainTags = {
  "ETH",
  "BSC",
  "BASE",
  "ARB",
  "POL",
  "POLYGON",
  "SOL",
  "TRX",
  "AVAX",
  "AVAXC",
  "ROB",
};

PegarouteMaxFamily pegarouteMaxFamily(CryptoCurrency currency) {
  if (currency == CryptoCurrency.ltcmweb) {
    return PegarouteMaxFamily.none;
  }
  if (currency is Erc20Token || currency is SPLToken || currency is TronToken) {
    return PegarouteMaxFamily.token;
  }
  if (_evmNativeCurrencies.contains(currency)) {
    return PegarouteMaxFamily.evmNative;
  }
  if (_utxoNativeCurrencies.contains(currency)) {
    return PegarouteMaxFamily.utxoNative;
  }
  final tag = currency.tag?.toUpperCase();
  if (tag != null && _tokenChainTags.contains(tag)) {
    return PegarouteMaxFamily.token;
  }
  return PegarouteMaxFamily.none;
}

/// Exact maximum Pegaroute can quote and later send a non-sendAll transaction for.
Future<Money> pegarouteMaxAmount(
  WalletBase wallet,
  Money balance,
  TransactionPriority? priority, {
  int? customFeeRate,
}) async {
  final currency = balance.currency;
  if (currency is! CryptoCurrency) {
    throw StateError("Unsupported currency");
  }
  if (balance.amount <= BigInt.zero) {
    throw StateError("No spendable amount after the fee reserve");
  }

  switch (pegarouteMaxFamily(currency)) {
    case PegarouteMaxFamily.token:
      return balance;
    case PegarouteMaxFamily.evmNative:
      // Cake has no priority on chains without a priority fee (Arbitrum, Robinhood Chain)
      final chainId = wallet.chainId;
      if (priority == null && (chainId == null || (evm?.hasPriorityFee(chainId) ?? true))) {
        throw StateError("Fee priority is unavailable");
      }
      await wallet.updateEstimatedFeesParams(priority);
      final fee = BigInt.tryParse(evm?.getEVMNativeEstimatedFee(wallet) ?? "");
      if (fee == null || fee <= BigInt.zero) {
        throw StateError("Fee estimate is unavailable");
      }
      final tenPercent = fee * BigInt.from(11) ~/ BigInt.from(10);
      final floor = fee + BigInt.from(10000);
      final buffered = tenPercent > floor ? tenPercent : floor;
      final reserve = buffered * BigInt.from(12) ~/ BigInt.from(10);
      if (reserve >= balance.amount) {
        throw StateError("No spendable amount after the fee reserve");
      }
      return balance.copyWith(amount: balance.amount - reserve);
    case PegarouteMaxFamily.utxoNative:
      if (priority == null) {
        throw StateError("Fee priority is unavailable");
      }
      if (wallet is! CoinControlWallet) {
        throw StateError("Fee estimate is unavailable");
      }
      final coinType = wallet.type == WalletType.litecoin
          ? UnspentCoinType.nonMweb
          : UnspentCoinType.any;
      final estimate = await wallet.estimateSendAllAmount(
        priority: priority,
        coinType: coinType,
        customFeeRate: customFeeRate,
      );
      final estimateCurrency = estimate.currency;
      if (estimateCurrency is! CryptoCurrency ||
          estimateCurrency.decimals != currency.decimals ||
          !estimateCurrency.isSameAsset(currency) ||
          estimate.amount <= BigInt.zero ||
          estimate.amount >= balance.amount) {
        throw StateError("No spendable amount after the fee reserve");
      }
      final fee = balance.amount - estimate.amount;
      final margin = fee * BigInt.from(20) ~/ BigInt.from(100);
      final safe = estimate.amount - margin;
      if (safe <= BigInt.zero) {
        throw StateError("No spendable amount after the fee reserve");
      }
      return balance.copyWith(amount: safe);
    case PegarouteMaxFamily.none:
      throw StateError("Swap-all is unavailable for this wallet");
  }
}
