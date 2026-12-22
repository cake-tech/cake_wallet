import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/core/address_validator.dart";
import "package:cake_wallet/entities/calculate_fiat_amount_raw.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_value_mode.dart";
import "package:cake_wallet/entities/priority_for_wallet_type.dart";
import "package:cake_wallet/entities/transaction_description.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/monero/monero.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/solana/solana.dart";
import "package:cake_wallet/src/screens/transaction_details/address_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/confirmations_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/rbf_details_list_fee_picker_item.dart";
import "package:cake_wallet/src/screens/transaction_details/standart_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/transaction_details_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/transaction_expandable_list_item.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/tron/tron.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cake_wallet/zano/zano.dart";
import "package:collection/collection.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_amount_format.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/foundation.dart";
import "package:hive/hive.dart";
import "package:intl/intl.dart";
import "package:mobx/mobx.dart";
import "package:url_launcher/url_launcher.dart";

part "transaction_details_view_model.g.dart";

bool _trueFunc(_) => true;

/// We're adding a regex here so we can remove any already saved address that has the account in it.
/// In the refactor, we will make another separate variable for accounts and the UI would handle it as needed.
String _moneroRecipientAddressForDisplay(String raw, WalletType walletType) {
  if (walletType != WalletType.monero || raw.isEmpty) {
    return raw;
  }

  final compact = raw.replaceAll(RegExp(r"\s"), "");
  final match = RegExp(
    r"4[0-9a-zA-Z]{94}|8[0-9a-zA-Z]{94}|[0-9a-zA-Z]{106}",
    caseSensitive: false,
  ).firstMatch(compact);
  return match?.group(0) ?? raw.trim();
}

bool isLightning(TransactionInfo tx) => (tx.additionalInfo["isLightning"] as bool?) ?? false;

bool hasLightningPreimage(TransactionInfo tx) => (tx.additionalInfo["preimage"] as String?) != null;

class TxDetailRowDefinition {
  TxDetailRowDefinition({
    required this.keyString,
    required this.title,
    required this.valueGetter,
    this.applicable = _trueFunc,
    this.listItemBuilder = StandartListItem.new,
  });

  final String keyString;
  final String title;
  final String Function(TransactionDetailsViewModelBase) valueGetter;
  final bool Function(TransactionDetailsViewModelBase) applicable;
  final dynamic Function({
    required String title,
    required String value,
    required Key key,
  }) listItemBuilder;

  static const dateKey = "standard_list_item_transaction_details_date_key";
  static const feeKey = "standard_list_item_transaction_details_fee_key";

  static final List<TxDetailRowDefinition> defs = [
    TxDetailRowDefinition(
      keyString: dateKey,
      title: S.current.transaction_details_date,
      valueGetter: (vm) => DateFormat("d MMMM yyyy, HH:mm", vm._appStore.settingsStore.languageCode)
          .format(vm.transactionInfo.date),
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_height_key",
      title: S.current.transaction_details_height,
      valueGetter: (vm) => vm.transactionInfo.height?.toString() ?? "",
      applicable: (vm) =>
          ![WalletType.solana, WalletType.tron].contains(vm.wallet.type) ||
          !isLightning(vm.transactionInfo),
    ),
    TxDetailRowDefinition(
      keyString: feeKey,
      title: S.current.transaction_details_fee,
      valueGetter: (vm) => vm.feeAmount,
      applicable: (vm) =>
          vm.wallet.type != WalletType.nano &&
          (vm.transactionInfo.fee?.toStringWithSymbol() ?? "").isNotEmpty,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_confirmations_key",
      title: S.current.confirmations,
      valueGetter: (vm) => "${vm.transactionInfo.confirmations}/${vm.neededConfirmations}",
      applicable: (vm) =>
          [...electrumWalletTypes, ...evmWalletTypes, WalletType.zcash, WalletType.monero]
              .contains(vm.wallet.type) &&
          !isLightning(vm.transactionInfo),
      listItemBuilder: ConfirmationsListItem.new,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_recipient_address_key",
      title: S.current.transaction_details_recipient_address,
      valueGetter: (vm) {
        String? ret;

        switch (vm.wallet.type) {
          case WalletType.monero:
            if (vm.transactionInfo.direction == TransactionDirection.incoming) {
              ret = monero!.getTransactionAddress(
                vm.wallet,
                vm.transactionInfo.additionalInfo["accountIndex"] as int,
                vm.transactionInfo.additionalInfo["addressIndex"] as int,
              );
            }
          case WalletType.bitcoin:
            ret = (bitcoin!.getTransactionAddresses(vm.wallet, vm.transactionInfo) ?? [])
                    .firstOrNull ??
                "";
          case WalletType.tron:
            if (vm.transactionInfo.to != null) {
              ret = tron!.getTronBase58Address(vm.transactionInfo.to!, vm.wallet);
            }
          default:
            break;
        }
        ret ??= vm.transactionInfo.to ?? "";

        final resolvedAddress = _moneroRecipientAddressForDisplay(ret, vm.wallet.type);
        vm.isRecipientAddressShown = resolvedAddress.isNotEmpty;
        return resolvedAddress;
      },
      applicable: (vm) =>
          vm.showRecipientAddress &&
          (vm.transactionInfo.to != null ||
              [WalletType.monero, WalletType.tron].contains(vm.wallet.type) ||
              vm.wallet.type == WalletType.bitcoin &&
                  vm.transactionInfo.direction == TransactionDirection.incoming),
      listItemBuilder: AddressListItem.new,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_source_address_key",
      title: S.current.transaction_details_source_address,
      valueGetter: (vm) {
        switch (vm.wallet.type) {
          case WalletType.tron:
            return tron!.getTronBase58Address(vm.transactionInfo.from!, vm.wallet);
          default:
            return vm.transactionInfo.from!;
        }
      },
      applicable: (vm) => vm.transactionInfo.from != null,
      listItemBuilder: AddressListItem.new,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_address_label_key",
      title: S.current.address_label,
      valueGetter: (vm) => monero!.getSubaddressLabel(
        vm.wallet,
        vm.transactionInfo.additionalInfo["accountIndex"] as int,
        vm.transactionInfo.additionalInfo["addressIndex"] as int,
      ),
      applicable: (vm) => vm.wallet.type == WalletType.monero,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_key",
      title: S.current.transaction_key,
      valueGetter: (vm) {
        final descriptionKey =
            "${vm.transactionInfo.txHash}_${vm.wallet.walletAddresses.primaryAddress}";

        final description = vm.transactionDescriptionBox.values.firstWhere(
          (val) => val.id == descriptionKey || val.id == vm.transactionInfo.txHash,
          orElse: () => TransactionDescription(id: descriptionKey),
        );
        return vm.transactionInfo.additionalInfo["key"] as String? ??
            description.transactionKey ??
            "";
      },
      applicable: (vm) => vm.wallet.type == WalletType.monero,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_lightning_preimage_key",
      title: S.current.transaction_preimage,
      valueGetter: (vm) => vm.transactionInfo.additionalInfo["preimage"] as String? ?? "",
      applicable: (vm) =>
          hasLightningPreimage(vm.transactionInfo) && isLightning(vm.transactionInfo),
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_confirmed_key",
      title: S.current.confirmed_tx,
      valueGetter: (vm) => (vm.transactionInfo.confirmations > 0).toString(),
      applicable: (vm) => vm.wallet.type == WalletType.nano,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_memo_key",
      title: S.current.memo,
      valueGetter: (vm) => vm.transactionInfo.additionalInfo["memo"] as String,
      applicable: (vm) =>
          (vm.wallet.type == WalletType.zcash || isLightning(vm.transactionInfo)) &&
          vm.transactionInfo.additionalInfo["memo"] != null,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_asset_id_key",
      title: "Asset ID",
      valueGetter: (vm) =>
          vm.transactionInfo.additionalInfo["assetId"] as String? ?? "Unknown asset id",
      applicable: (vm) => vm.wallet.type == WalletType.zano,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_comment_key",
      title: S.current.transaction_details_title,
      valueGetter: (vm) => vm.transactionInfo.additionalInfo["comment"] as String? ?? "",
      applicable: (vm) => vm.wallet.type == WalletType.zano,
    ),
    TxDetailRowDefinition(
      keyString: "standard_list_item_transaction_details_id_key",
      title: S.current.transaction_details_transaction_id,
      valueGetter: (vm) => vm.transactionInfo.txHash,
    ),
  ];
}

class TransactionDetailsViewModel = TransactionDetailsViewModelBase
    with _$TransactionDetailsViewModel;

abstract class TransactionDetailsViewModelBase with Store {
  TransactionDetailsViewModelBase({
    required this.transactionInfo,
    required this.transactionDescriptionBox,
    required this.wallet,
    required AppStore appStore,
    required FiatConversionStore fiatConversionStore,
    required this.sendViewModel,
    this.canReplaceByFee = false,
  })  : items = [],
        rbfListItems = [],
        newFee = 0,
        isRecipientAddressShown = false,
        _appStore = appStore,
        _fiatConversionStore = fiatConversionStore,
        showRecipientAddress = appStore.settingsStore.shouldSaveRecipientAddress {
    final tx = transactionInfo;

    for (final def in TxDetailRowDefinition.defs) {
      if (def.applicable(this)) {
        items.add(
          def.listItemBuilder(
            title: def.title,
            value: def.valueGetter(this),
            key: ValueKey(def.keyString),
          ) as TransactionDetailsListItem,
        );
      }
    }

    _checkForRBF(tx);

    final descriptionKey = "${transactionInfo.txHash}_${wallet.walletAddresses.primaryAddress}";
    final description = transactionDescriptionBox.values.firstWhere(
      (val) => val.id == descriptionKey || val.id == transactionInfo.txHash,
      orElse: () => TransactionDescription(id: descriptionKey),
    );

    if (showRecipientAddress && !isRecipientAddressShown) {
      final recipientAddress = description.recipientAddress;

      if (recipientAddress?.isNotEmpty ?? false) {
        final recipientAddressForDisplay =
            _moneroRecipientAddressForDisplay(recipientAddress!, wallet.type);
        items.add(
          AddressListItem(
            title: S.current.transaction_details_recipient_address,
            value: recipientAddressForDisplay,
            key: ValueKey("standard_list_item_transaction_details_saved_recipient_address_key"),
          ),
        );
      }
    }
  }

  final TransactionInfo transactionInfo;
  final Box<TransactionDescription> transactionDescriptionBox;
  final WalletBase wallet;
  final SendViewModel sendViewModel;
  final AppStore _appStore;
  final FiatConversionStore _fiatConversionStore;

  final List<TransactionDetailsListItem> items;
  final List<TransactionDetailsListItem> rbfListItems;
  bool showRecipientAddress;
  bool isRecipientAddressShown;
  int newFee;
  String? rawTransaction;
  TransactionPriority? transactionPriority;

  void updateNote(String note) {
    final descriptionKey = "${transactionInfo.txHash}_${wallet.walletAddresses.primaryAddress}";
    final description = transactionDescriptionBox.values.firstWhere(
      (val) => val.id == descriptionKey || val.id == transactionInfo.txHash,
      orElse: () => TransactionDescription(id: descriptionKey),
    );

    description.transactionNote = note;

    if (description.isInBox) {
      description.save();
    } else {
      transactionDescriptionBox.add(description);
    }
  }

  String get note {
    final descriptionKey = "${transactionInfo.txHash}_${wallet.walletAddresses.primaryAddress}";
    final description = transactionDescriptionBox.values.firstWhereOrNull(
      (val) => val.id == descriptionKey || val.id == transactionInfo.txHash,
    );
    return description?.transactionNote ?? "";
  }

  CryptoCurrency get transactionAsset {
    if (isEVMCompatibleChain(wallet.type)) {
      return evm!.assetOfTransaction(wallet, transactionInfo);
    }

    if (isLightning(transactionInfo)) {
      return CryptoCurrency.btcln;
    }

    return switch (wallet.type) {
      WalletType.solana => solana!.assetOfTransaction(wallet, transactionInfo),
      WalletType.tron => tron!.assetOfTransaction(wallet, transactionInfo),
      WalletType.zano => zano!.assetOfTransaction(wallet, transactionInfo) ?? CryptoCurrency.zano,
      _ => walletTypeToCryptoCurrency(wallet.type)
    };
  }

  Money get _transactionAmount {
    final pjNetFlow = transactionInfo.additionalInfo["pjNetFlow"];
    if (pjNetFlow is int) {
      if (pjNetFlow > 0) {
        return Money(BigInt.from(pjNetFlow), transactionInfo.amount.currency);
      }
      return Money(BigInt.from(pjNetFlow.abs()), transactionInfo.amount.currency);
    }
    return transactionInfo.amount;
  }

  TransactionDirection get transactionDirection {
    final isPayjoin = transactionInfo.additionalInfo["isPayjoin"] == true;
    if (!isPayjoin) {
      return transactionInfo.direction;
    }
    final pjNetFlow = transactionInfo.additionalInfo["pjNetFlow"];
    if (pjNetFlow is int) {
      return pjNetFlow > 0 ? TransactionDirection.incoming : TransactionDirection.outgoing;
    }
    final stored = transactionInfo.additionalInfo["payjoinDirection"];
    if (stored is String) {
      return TransactionDirection.values.byName(stored);
    }
    return transactionInfo.direction;
  }

  @computed
  String get transactionAmount {
    final amount = _appStore.amountParsingProxy.asDisplayStringWithSymbol(_transactionAmount);
    if (transactionInfo.isReplaced == true || _transactionAmount.isZero) {
      return amount;
    }

    return transactionDirection == TransactionDirection.incoming ? "+$amount" : "-$amount";
  }

  @computed
  String get feeAmount =>
      _appStore.amountParsingProxy.asDisplayStringWithSymbol(transactionInfo.fee!);

  @computed
  String get transactionCopyAmount => _appStore.amountParsingProxy.asDisplayString(_transactionAmount);

  FiatValueMode get fiatValueMode => _appStore.settingsStore.fiatValueMode;

  String? fiatAmount(FiatValueMode mode) =>
      _fiatAmount(double.parse(_transactionAmount.toString()), transactionAsset, mode);

  String? get feeFiatAmount {
    final fee = transactionInfo.fee;
    return fee == null
        ? null
        : _fiatAmount(double.parse(fee.toString()), wallet.currency, fiatValueMode);
  }

  String? get currentPriceDescription {
    final price = _fiatAmount(1, transactionAsset, FiatValueMode.current);
    if (price == null) {
      return null;
    }

    final date =
        DateFormat("d MMM yyyy", _appStore.settingsStore.languageCode).format(DateTime.now());
    return "$date (1 ${transactionAsset.title} = $price)";
  }

  String? _fiatAmount(double cryptoAmount, CryptoCurrency asset, FiatValueMode mode) {
    final settingsStore = _appStore.settingsStore;
    if (settingsStore.fiatApiMode == FiatApiMode.disabled) {
      return null;
    }

    final crypto = asset == CryptoCurrency.btcln ? CryptoCurrency.btc : asset;
    final price = mode == FiatValueMode.historical
        ? _fiatConversionStore.historicalPrice(crypto, transactionInfo.date)
        : _fiatConversionStore.prices[crypto];
    if (price == null || price <= 0) {
      return null;
    }

    final fiatAmount = calculateFiatAmountRaw(cryptoAmount: cryptoAmount, price: price)
        .withLocalSeperator(settingsStore.languageCode);
    return settingsStore.fiatCurrency.formatFor(fiatAmount, isoCode: settingsStore.showFiatIsoCode);
  }

  // TODO(malik1004x): integrate these getters with the TransactionInfo object
  String get formattedPendingStatus {
    switch (wallet.type) {
      case WalletType.monero:
      case WalletType.haven:
      case WalletType.zano:
        if (transactionInfo.confirmations >= 0 && transactionInfo.confirmations < 10) {
          return " (${transactionInfo.confirmations}/10)";
        }
        break;
      case WalletType.wownero:
        if (transactionInfo.confirmations >= 0 && transactionInfo.confirmations < 3) {
          return " (${transactionInfo.confirmations}/3)";
        }
        break;
      case WalletType.litecoin:
        final isPegIn = (transactionInfo.additionalInfo["isPegIn"] as bool?) ?? false;
        final isPegOut = (transactionInfo.additionalInfo["isPegOut"] as bool?) ?? false;
        final fromPegOut = (transactionInfo.additionalInfo["fromPegOut"] as bool?) ?? false;
        String str = "";
        if (transactionInfo.confirmations <= 0) {
          str = S.current.pending;
        }
        if ((isPegOut || fromPegOut) &&
            transactionInfo.confirmations >= 0 &&
            transactionInfo.confirmations < 6) {
          str = " (${transactionInfo.confirmations}/6)";
        }
        if (isPegIn) {
          str += " (Peg In)";
        }
        if (isPegOut) {
          str += " (Peg Out)";
        }
        return str;
      default:
        return "";
    }

    return "";
  }

  String get formattedStatus {
    if ([
      WalletType.monero,
      WalletType.haven,
      WalletType.wownero,
      WalletType.litecoin,
      WalletType.zano,
    ].contains(wallet.type)) {
      return formattedPendingStatus;
    }

    return transactionInfo.isPending ? S.current.pending : "";
  }

  int get neededConfirmations {
    switch (wallet.type) {
      case WalletType.monero:
      case WalletType.haven:
      case WalletType.zano:
        return 10;
      case WalletType.wownero:
        return 3;
      case WalletType.litecoin:
        final isPegOut = (transactionInfo.additionalInfo["isPegOut"] as bool?) ?? false;
        final fromPegOut = (transactionInfo.additionalInfo["fromPegOut"] as bool?) ?? false;
        if (isPegOut || fromPegOut) {
          return 6;
        }
      default:
        return 0;
    }
    return 0;
  }

  String get formattedTitle {
    if (transactionInfo.additionalInfo['isIronwoodMigration'] == true) {
      return 'Migration';
    }
    if (transactionInfo.additionalInfo['isAutoShield'] == true) {
      return S.current.shielding;
    }
    final isIncoming = transactionDirection == TransactionDirection.incoming;
    if (formattedStatus.isNotEmpty) {
      return isIncoming ? S.current.received : S.current.sent;
    }

    return isIncoming ? S.current.received_transaction : S.current.sent_transaction;
  }

  @observable
  bool canReplaceByFee;

  String get _explorerUrl {
    final txId = transactionInfo.txHash;
    if (wallet.chainId != null) {
      final explorerUrl = evm!.getExplorerUrlForChainId(wallet.chainId!);
      if (explorerUrl != null) {
        return "$explorerUrl/tx/${txId}";
      }
    }

    switch (wallet.type) {
      case WalletType.monero:
        return "https://monero.com/tx/${txId}";
      case WalletType.bitcoin:
        return isLightning(transactionInfo)
            ? "https://sparkscan.io/tx/${txId}"
            : 'https://mempool.cakewallet.com/${wallet.isTestnet ? "testnet/" : ""}tx/${txId}';
      case WalletType.litecoin:
        return bitcoin!.txIsMweb(transactionInfo)
            ? "https://www.mwebexplorer.com/blocks/block/${transactionInfo.height}"
            : "https://blockchair.com/litecoin/transaction/${txId}";
      case WalletType.bitcoinCash:
        return "https://blockchair.com/bitcoin-cash/transaction/${txId}";
      case WalletType.haven:
        return "https://explorer.havenprotocol.org/search?value=${txId}";
      case WalletType.ethereum:
        return "https://etherscan.io/tx/${txId}";
      case WalletType.base:
        return "https://basescan.org/tx/${txId}";
      case WalletType.arbitrum:
        return "https://arbiscan.io/tx/${txId}";
      case WalletType.bsc:
        return "https://bscscan.com/tx/${txId}";
      case WalletType.robinhood:
        return "https://robinhoodchain.blockscout.com/tx/${txId}";
      case WalletType.polygon:
        return "https://polygonscan.com/tx/${txId}";
      case WalletType.nano:
        return "https://nanexplorer.com/nano/block/${txId}";
      case WalletType.banano:
        return "https://nanexplorer.com/banano/block/${txId}";
      case WalletType.solana:
        return "https://solscan.io/tx/${txId}";
      case WalletType.tron:
        return "https://tronscan.org/#/transaction/${txId}";
      case WalletType.wownero:
        return "https://explore.wownero.com/tx/${txId}";
      case WalletType.zano:
        return "https://explorer.zano.org/transaction/${txId}";
      case WalletType.decred:
        return 'https://${wallet.isTestnet ? "testnet" : "dcrdata"}.decred.org/tx/${txId.split(':')[0]}';
      case WalletType.dogecoin:
        return "https://blockchair.com/dogecoin/transaction/${txId}";
      case WalletType.zcash:
        return "https://blockchair.com/zcash/transaction/${txId}";
      case WalletType.none:
        return "";
    }
  }

  String get explorerDescription => S.current.view_transaction_on + Uri.parse(_explorerUrl).host;

  void launchExplorer() {
    launchUrl(Uri.parse(_explorerUrl), mode: LaunchMode.externalApplication);
  }

  void addBumpFeesListItems(TransactionInfo tx, String rawTransaction) {
    transactionPriority = bitcoin!.getBitcoinTransactionPriorityMedium();
    final inputsCount = (transactionInfo.inputAddresses?.isEmpty ?? true)
        ? 1
        : transactionInfo.inputAddresses!.length;
    final outputsCount = (transactionInfo.outputAddresses?.isEmpty ?? true)
        ? 1
        : transactionInfo.outputAddresses!.length;

    newFee = bitcoin!.getFeeAmountForPriority(
      wallet,
      bitcoin!.getBitcoinTransactionPriorityMedium(),
      inputsCount,
      outputsCount,
    );

    rbfListItems.add(
      StandartListItem(
        title: S.current.old_fee,
        value: tx.fee?.toStringWithSymbol() ?? "0.0",
        key: const ValueKey("standard_list_item_rbf_old_fee_key"),
      ),
    );

    if (transactionInfo.fee != null && rawTransaction.isNotEmpty) {
      final size = bitcoin!.getTransactionVSize(wallet, rawTransaction);
      final recommendedRate = (transactionInfo.fee! / BigInt.from(size)) +
          transactionInfo.fee!.copyWith(amount: BigInt.one);

      rbfListItems.add(
        StandartListItem(title: "New recommended fee rate", value: "$recommendedRate sat/byte"),
      );
    }

    final priorities = priorityForWalletType(wallet.type);
    final selectedItem = priorities.indexOf(sendViewModel.feesViewModel.transactionPriority);
    final customItem = priorities.firstWhereOrNull(
      (element) => element == sendViewModel.feesViewModel.bitcoinTransactionPriorityCustom,
    );
    final customItemIndex = customItem != null ? priorities.indexOf(customItem) : null;
    final maxCustomFeeRate = sendViewModel.feesViewModel.maxCustomFeeRate?.toDouble();

    rbfListItems.add(
      StandardPickerListItem(
        key: const ValueKey("standard_picker_list_item_transaction_priorities_key"),
        title: S.current.estimated_new_fee,
        value: "${bitcoin!.formatterBitcoinAmountToString(amount: newFee)} ${wallet.currency}",
        items: priorityForWalletType(wallet.type),
        customValue: _appStore.settingsStore.customBitcoinFeeRate.toDouble(),
        maxValue: maxCustomFeeRate,
        selectedIdx: selectedItem,
        customItemIndex: customItemIndex ?? 0,
        displayItem: (dynamic priority, sliderValue) =>
            sendViewModel.feesViewModel.displayFeeRate(priority, sliderValue.round()),
        onSliderChanged: (newValue) => setNewFee(value: newValue, priority: transactionPriority!),
        onItemSelected: (dynamic item, sliderValue) {
          transactionPriority = item as TransactionPriority;
          return setNewFee(value: sliderValue, priority: transactionPriority!);
        },
      ),
    );

    if (transactionInfo.inputAddresses != null && transactionInfo.inputAddresses!.isNotEmpty) {
      rbfListItems.add(
        StandardExpandableListItem(
          key: const ValueKey("standard_expandable_list_item_transaction_input_addresses_key"),
          title: S.current.inputs,
          expandableItems: transactionInfo.inputAddresses!,
        ),
      );
    }

    if (transactionInfo.outputAddresses != null && transactionInfo.outputAddresses!.isNotEmpty) {
      final outputAddresses = transactionInfo.outputAddresses!.map((element) {
        if (element.contains("OP_RETURN:") && element.length > 40) {
          return "${element.substring(0, 40)}...";
        }
        return element;
      }).toList();

      rbfListItems.add(
        StandardExpandableListItem(
          title: S.current.outputs,
          expandableItems: outputAddresses,
          key: const ValueKey("standard_expandable_list_item_transaction_output_addresses_key"),
        ),
      );
    }
  }

  @action
  Future<void> _checkForRBF(TransactionInfo tx) async {
    if (wallet.type == WalletType.bitcoin &&
        transactionInfo.direction == TransactionDirection.outgoing) {
      final descriptionKey = "${transactionInfo.txHash}_${wallet.walletAddresses.primaryAddress}";
      final description = transactionDescriptionBox.values
          .firstWhereOrNull((val) => val.id == descriptionKey || val.id == transactionInfo.txHash);

      if (RegExp(AddressValidator.silentPaymentAddressPatternMainnet)
          .hasMatch(description?.recipientAddress ?? "")) {
        canReplaceByFee = false;
        return;
      }

      rawTransaction = await bitcoin!.canReplaceByFee(wallet, tx);
      if (rawTransaction != null) {
        canReplaceByFee = true;
      }
    }
  }

  String setNewFee({required TransactionPriority priority, double? value}) {
    newFee = priority == bitcoin!.getBitcoinTransactionPriorityCustom() && value != null
        ? bitcoin!.feeAmountWithFeeRate(
            wallet,
            value.round(),
            transactionInfo.inputAddresses?.length ?? 1,
            transactionInfo.outputAddresses?.length ?? 1,
          )
        : bitcoin!.getFeeAmountForPriority(
            wallet,
            priority,
            transactionInfo.inputAddresses?.length ?? 1,
            transactionInfo.outputAddresses?.length ?? 1,
          );

    return bitcoin!.formatterBitcoinAmountToString(amount: newFee);
  }

  void replaceByFee(String newFee) => sendViewModel.replaceByFee(transactionInfo, newFee);
}
