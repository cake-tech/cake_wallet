import 'package:cake_wallet/entities/balance_display_mode.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/solana/solana.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/tron/tron.dart';
import 'package:cake_wallet/zano/zano.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_amount_format.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_info.dart';
import 'package:cake_wallet/view_model/dashboard/action_list_item.dart';
import 'package:cake_wallet/entities/calculate_fiat_amount_raw.dart';
import 'package:cake_wallet/view_model/dashboard/balance_view_model.dart';
import 'package:cw_core/keyable.dart';
import 'package:cw_core/wallet_type.dart';

class TransactionListItem extends ActionListItem with Keyable {
  TransactionListItem({
    required this.transaction,
    required this.balanceViewModel,
    required AppStore appStore,
    required super.key,
  }) : _appStore = appStore;

  final TransactionInfo transaction;
  final BalanceViewModel balanceViewModel;
  final AppStore _appStore;

  double get price => balanceViewModel.price;

  FiatCurrency get fiatCurrency => _appStore.settingsStore.fiatCurrency;

  BalanceDisplayMode get displayMode => balanceViewModel.displayMode;

  @override
  dynamic get keyIndex => transaction.id;

  bool get hasTokens =>
      isEVMCompatibleChain(balanceViewModel.wallet.type) ||
      balanceViewModel.wallet.type == WalletType.solana ||
      balanceViewModel.wallet.type == WalletType.tron;

  Money get displayAmount {
    final pjNetFlow = transaction.additionalInfo['pjNetFlow'];
    if (pjNetFlow is int) {
      if (pjNetFlow > 0) {
        return Money.fromInt(pjNetFlow, transaction.amount.currency);
      }
      return Money.fromInt(pjNetFlow.abs(), transaction.amount.currency);
    }
    return transaction.amount;
  }

  String get formattedCryptoAmount {
    if (displayMode == BalanceDisplayMode.hiddenBalance) return '---';
    if (balanceViewModel.wallet.type == WalletType.bitcoin) {
      return _appStore.amountParsingProxy
          .asDisplayStringWithSymbol(displayAmount)
          .withLocalSeperator(_appStore.settingsStore.languageCode);
    }

    return displayAmount.toStringWithSymbol(fractionalDigits: 8);
  }

  TransactionDirection get displayDirection {
    final isPayjoin = transaction.additionalInfo['isPayjoin'] == true;
    if (!isPayjoin) return transaction.direction;
    final pjNetFlow = transaction.additionalInfo['pjNetFlow'];
    if (pjNetFlow is int) {
      return pjNetFlow > 0 ? TransactionDirection.incoming : TransactionDirection.outgoing;
    }
    final stored = transaction.additionalInfo['payjoinDirection'];
    if (stored is String) {
      return TransactionDirection.values.byName(stored);
    }
    return transaction.direction;
  }

  static final _whitespace = RegExp(r"\s+");

  String noteTitle(String note) {
    if (displayMode == BalanceDisplayMode.hiddenBalance ||
        transaction.isPending ||
        transaction.additionalInfo["isIronwoodMigration"] == true ||
        transaction.additionalInfo["isAutoShield"] == true) {
      return "";
    }

    return note.replaceAll(_whitespace, " ").trim();
  }

  String get formattedTitle {

    if (transaction.additionalInfo['isIronwoodMigration'] == true) {
      return 'Migration';
    }
    final isPayjoin = transaction.additionalInfo['isPayjoin'] == true;
    final displayDirection = this.displayDirection;

    if (transaction.additionalInfo['isAutoShield'] == true) {
      if (transaction.isPending) {
        final status = formattedStatus;
        final baseString = S.current.shielding;
        return status.isNotEmpty ? "$baseString $status" : "$baseString...";
      }
      return S.current.shielding;
    }
    if (transaction.additionalInfo["isSelfSend"] == true) {
      return transaction.isPending ? "${S.current.self_transfer}..." : S.current.self_transfer;
    }
    if (transaction.isPending) {
      final status = formattedStatus;
      final baseString = displayDirection == TransactionDirection.incoming
          ? S.current.receiving
          : S.current.sending;
      final payjoin = isPayjoin ? " Payjoin" : "";
      if (isPayjoin) {
        return status.isNotEmpty ? "$baseString$payjoin $status" : "$baseString$payjoin...";
      }
      return status.isNotEmpty ? "$baseString $status" : "$baseString...";
    }

    if (isPayjoin) {
      final baseString = displayDirection == TransactionDirection.incoming
          ? S.current.received
          : S.current.sent;
      return "$baseString Payjoin";
    }

    if (displayDirection == TransactionDirection.incoming) {
      return S.current.received;
    }

    return S.current.sent;
  }

  int get neededConfirmations {
    switch (balanceViewModel.wallet.type) {
      case WalletType.monero:
      case WalletType.haven:
      case WalletType.zano:
        return 10;
      case WalletType.wownero:
        return 3;
      case WalletType.litecoin:
        bool isPegOut = (transaction.additionalInfo["isPegOut"] as bool?) ?? false;
        bool fromPegOut = (transaction.additionalInfo["fromPegOut"] as bool?) ?? false;
        if (isPegOut || fromPegOut) return 6;
      case WalletType.pivx:
        // Shielded txs carry the confirmations their notes need; transparent none.
        return transaction.additionalInfo['pivxRequiredConfirmations'] as int? ?? 0;
      default:
        return 0;
    }
    return 0;
  }

  String get formattedPendingStatus {
    switch (balanceViewModel.wallet.type) {
      case WalletType.monero:
      case WalletType.haven:
      case WalletType.zano:
        if (transaction.confirmations >= 0 && transaction.confirmations < 10) {
          return ' (${transaction.confirmations}/10)';
        }
        break;
      case WalletType.wownero:
        if (transaction.confirmations >= 0 && transaction.confirmations < 3) {
          return ' (${transaction.confirmations}/3)';
        }
        break;
      case WalletType.litecoin:
        bool isPegIn = (transaction.additionalInfo["isPegIn"] as bool?) ?? false;
        bool isPegOut = (transaction.additionalInfo["isPegOut"] as bool?) ?? false;
        bool fromPegOut = (transaction.additionalInfo["fromPegOut"] as bool?) ?? false;
        String str = '';
        if (transaction.confirmations <= 0) {
          str = S.current.pending;
        }
        if ((isPegOut || fromPegOut) &&
            transaction.confirmations >= 0 &&
            transaction.confirmations < 6) {
          str = " (${transaction.confirmations}/6)";
        }
        if (isPegIn) {
          str += " (Mask)";
        }
        if (isPegOut) {
          str += " (Unmask)";
        }
        return str;
      case WalletType.pivx:
        final needed = neededConfirmations;
        if (transaction.confirmations >= 0 && transaction.confirmations < needed) {
          return ' (${transaction.confirmations}/$needed)';
        }
        break;
      default:
        return '';
    }

    return '';
  }

  String get formattedStatus {
    if ([
      WalletType.monero,
      WalletType.haven,
      WalletType.wownero,
      WalletType.litecoin,
      WalletType.pivx,
      WalletType.zano,
    ].contains(balanceViewModel.wallet.type)) {
      return formattedPendingStatus;
    }

    return "";
  }

  String get formattedType {
    if (transaction.evmSignatureName == 'approval') {
      return ' (${transaction.evmSignatureName})';
    }
    return '';
  }

  CryptoCurrency? get assetOfTransaction {
    try {
      if (isEVMCompatibleChain(balanceViewModel.wallet.type)) {
        final asset = evm!.assetOfTransaction(balanceViewModel.wallet, transaction);
        return asset;
      }

      if (balanceViewModel.wallet.type == WalletType.solana) {
        final asset = solana!.assetOfTransaction(balanceViewModel.wallet, transaction);
        return asset;
      }

      if (balanceViewModel.wallet.type == WalletType.tron) {
        final asset = tron!.assetOfTransaction(balanceViewModel.wallet, transaction);
        return asset;
      }
    } catch (e) {
      return null;
    }

    return null;
  }

  String get formattedFiatAmount {
    var amount = '';
    final amt = double.parse(displayAmount.toString());

    switch (balanceViewModel.wallet.type) {
      case WalletType.monero:
      case WalletType.wownero:
      case WalletType.bitcoin:
      case WalletType.litecoin:
      case WalletType.bitcoinCash:
      case WalletType.dogecoin:
      case WalletType.nano:
      case WalletType.decred:
      case WalletType.zcash:
      case WalletType.pivx:
        amount = calculateFiatAmountRaw(
          cryptoAmount: amt,
          price: price,
        ).withLocalSeperator(_appStore.settingsStore.languageCode);
      case WalletType.ethereum:
      case WalletType.polygon:
      case WalletType.base:
      case WalletType.arbitrum:
      case WalletType.bsc:
      case WalletType.robinhood:
        final asset = assetOfTransaction;
        final price = balanceViewModel.fiatConversionStore.prices[asset];
        amount = calculateFiatAmountRaw(
          cryptoAmount: amt,
          price: price,
        ).withLocalSeperator(_appStore.settingsStore.languageCode);
        break;
      case WalletType.solana:
        final asset = solana!.assetOfTransaction(balanceViewModel.wallet, transaction);
        final price = balanceViewModel.fiatConversionStore.prices[asset];
        amount = calculateFiatAmountRaw(
          cryptoAmount: amt,
          price: price,
        ).withLocalSeperator(_appStore.settingsStore.languageCode);
        break;
      case WalletType.tron:
        final asset = tron!.assetOfTransaction(balanceViewModel.wallet, transaction);
        final price = balanceViewModel.fiatConversionStore.prices[asset];
        amount = calculateFiatAmountRaw(
          cryptoAmount: amt,
          price: price,
        ).withLocalSeperator(_appStore.settingsStore.languageCode);
        break;
      case WalletType.zano:
        final asset = zano!.assetOfTransaction(balanceViewModel.wallet, transaction);
        if (asset == null) {
          amount = "0.00";
          break;
        }
        final price = balanceViewModel.fiatConversionStore.prices[asset];
        amount = calculateFiatAmountRaw(
          cryptoAmount: amt,
          price: price,
        ).withLocalSeperator(_appStore.settingsStore.languageCode);
        break;
      case WalletType.none:
      case WalletType.banano:
      case WalletType.haven:
        break;
    }

    transaction.changeFiatAmount(amount);
    return displayMode == BalanceDisplayMode.hiddenBalance
        ? '---'
        : fiatCurrency.formatFor(
            transaction.fiatAmount(),
            isoCode: _appStore.settingsStore.showFiatIsoCode,
          );
  }

  @override
  DateTime get date => transaction.date;

  @override
  bool operator ==(Object other) {
    if (other is TransactionListItem) {
      return other.transaction.txHash == transaction.txHash &&
          other.transaction.confirmations == transaction.confirmations &&
          other.transaction.isPending == transaction.isPending &&
          other.transaction.direction == transaction.direction;
    }
    return false;
  }
}
