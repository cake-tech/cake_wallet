import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/core/amount_parsing_proxy.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/transaction_description.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cake_wallet/view_model/transaction_details_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:hive/hive.dart";
import "package:intl/date_symbol_data_local.dart";
import "package:mobx/mobx.dart" show ObservableMap;
import "package:mocktail/mocktail.dart";

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockTransactionHistory extends Mock implements TransactionHistoryBase<TransactionInfo> {}

class _MockWalletAddresses extends Mock implements WalletAddresses {}

class _MockDescriptionBox extends Mock implements Box<TransactionDescription> {}

class _MockSendViewModel extends Mock implements SendViewModel {}

class _FakeBitcoin extends CWBitcoin {
  _FakeBitcoin({required this.hasFailed});

  final bool hasFailed;

  @override
  Future<String?> canReplaceByFee(Object wallet, Object transactionInfo) async => null;

  @override
  void prioritizeTransactionResolution(Object wallet, TransactionInfo transactionInfo) {}

  @override
  Future<TransactionInfo?> refreshTransactionIfStale(
    Object wallet,
    TransactionInfo transactionInfo,
  ) async => null;

  @override
  ({int resolvedInputs, int totalInputs, bool hasFailed}) transactionResolutionProgress(
    Object wallet,
    TransactionInfo transactionInfo,
  ) => (resolvedInputs: 0, totalInputs: 2, hasFailed: hasFailed);
}

class _Transaction extends TransactionInfo {
  _Transaction({
    required TransactionDirection direction,
    required int ownedInputs,
    int? fee,
    bool isAmountKnown = true,
  }) {
    id = "payment-id";
    this.direction = direction;
    amount = Money.fromInt(1000, CryptoCurrency.btc);
    this.fee = fee == null ? null : Money.fromInt(fee, CryptoCurrency.btc);
    isPending = false;
    date = DateTime(2026, 12, 17, 12);
    additionalInfo = {
      "totalInputCount": 2,
      "ownedInputs": List.filled(ownedInputs, <String, dynamic>{}),
      "txSize": 200,
      "isWalletDisplayAmountExact": isAmountKnown,
    };
  }
}

TransactionDetailsViewModel _viewModel(
  _Transaction transaction, {
  bool hasFailed = false,
  WalletType type = WalletType.bitcoin,
}) {
  final appBitcoin = bitcoin;
  bitcoin = _FakeBitcoin(hasFailed: hasFailed);
  addTearDown(() => bitcoin = appBitcoin);

  final appStore = _MockAppStore();
  final settings = _MockSettingsStore();
  final wallet = _MockWallet();
  final addresses = _MockWalletAddresses();
  final descriptions = _MockDescriptionBox();
  final history = _MockTransactionHistory();

  when(() => appStore.settingsStore).thenReturn(settings);
  when(
    () => appStore.amountParsingProxy,
  ).thenReturn(const AmountParsingProxy(BitcoinAmountDisplayMode.bitcoin));
  when(() => settings.shouldSaveRecipientAddress).thenReturn(false);
  when(() => settings.languageCode).thenReturn("en");
  when(() => wallet.type).thenReturn(type);
  when(() => wallet.walletAddresses).thenReturn(addresses);
  when(() => history.transactions).thenReturn(ObservableMap.of({transaction.id: transaction}));
  when(() => wallet.transactionHistory).thenReturn(history);
  when(() => addresses.primaryAddress).thenReturn("bc1qprimary");
  when(() => descriptions.values).thenReturn(<TransactionDescription>[]);

  return TransactionDetailsViewModel(
    transactionInfo: transaction,
    transactionDescriptionBox: descriptions,
    wallet: wallet,
    appStore: appStore,
    sendViewModel: _MockSendViewModel(),
  );
}

bool _hasFeeRow(TransactionDetailsViewModel viewModel) =>
    viewModel.items.any((item) => item.title == S.current.transaction_details_fee);

void main() {
  setUpAll(() async {
    await initializeDateFormatting("en");
    S.current = const S();
  });

  test("sending to ourselves shows the fee we paid", () {
    final viewModel = _viewModel(
      _Transaction(direction: TransactionDirection.incoming, ownedInputs: 2, fee: 15),
    );

    expect(_hasFeeRow(viewModel), isTrue);
    expect(viewModel.feeTitle, S.current.fee_paid);
  });

  test("a payment from someone else has no fee on the main page", () {
    for (final ownedInputs in [0, 1]) {
      final viewModel = _viewModel(
        _Transaction(direction: TransactionDirection.incoming, ownedInputs: ownedInputs, fee: 15),
      );

      expect(_hasFeeRow(viewModel), isFalse, reason: "ownedInputs=$ownedInputs");
    }
  });

  test("the fee row stays when the fee can't be loaded", () {
    final viewModel = _viewModel(
      _Transaction(direction: TransactionDirection.outgoing, ownedInputs: 2),
      hasFailed: true,
    );

    expect(viewModel.isFetchingFee, isFalse);
    expect(viewModel.isFeeLoadFailed, isTrue);
    expect(_hasFeeRow(viewModel), isTrue);
  });

  test("only the amount offers a retry while the amount is unknown too", () {
    final viewModel = _viewModel(
      _Transaction(direction: TransactionDirection.outgoing, ownedInputs: 2, isAmountKnown: false),
      hasFailed: true,
    );

    expect(viewModel.feeFetchFailed, isTrue);
    expect(_hasFeeRow(viewModel), isFalse);
  });

  test("only electrum wallets have an advanced info page", () {
    for (final type in WalletType.values) {
      final viewModel = _viewModel(
        _Transaction(direction: TransactionDirection.outgoing, ownedInputs: 0, fee: 15),
        type: type,
      );

      expect(viewModel.hasAdvancedInfo, electrumWalletTypes.contains(type), reason: "$type");
    }
  });

  test("coins without segwit show plain bytes", () {
    for (final (type, size, rate) in [
      (WalletType.bitcoin, "200 vB", "5.00 sat/vB"),
      (WalletType.litecoin, "200 vB", "5.00 sat/vB"),
      (WalletType.bitcoinCash, "200 bytes", "5.00 sat/byte"),
      (WalletType.dogecoin, "200 bytes", "5.00 sat/byte"),
    ]) {
      final viewModel = _viewModel(
        _Transaction(direction: TransactionDirection.outgoing, ownedInputs: 2, fee: 1000),
        type: type,
      );
      final values = viewModel.advancedItems.map((item) => item.value);

      expect(values, containsAll([size, rate]), reason: "$type");
    }
  });
}
