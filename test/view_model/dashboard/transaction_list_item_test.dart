import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/entities/fiat_value_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cake_wallet/view_model/dashboard/transaction_list_item.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/foundation.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" show ObservableMap;
import "package:mocktail/mocktail.dart";

class _MockBalanceViewModel extends Mock implements BalanceViewModel {}

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockFiatConversionStore extends Mock implements FiatConversionStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _FakeTransactionInfo extends TransactionInfo {
  _FakeTransactionInfo({
    required TransactionDirection direction,
    required bool isPending,
    required Map<String, dynamic> additionalInfo,
  }) {
    id = "tx1";
    txHash = "tx1";
    amount = Money.parse("0.124", CryptoCurrency.xmr);
    this.direction = direction;
    this.isPending = isPending;
    date = DateTime.utc(2026, 11, 19, 16, 15);
    confirmations = isPending ? 0 : 10;
    this.additionalInfo.addAll(additionalInfo);
  }
}

void main() {
  late _MockBalanceViewModel balanceViewModel;
  late _MockAppStore appStore;

  setUpAll(() => S.current = const S());

  setUp(() {
    appStore = _MockAppStore();
    balanceViewModel = _MockBalanceViewModel();
    final wallet = _MockWallet();
    when(() => wallet.type).thenReturn(WalletType.monero);
    when(() => wallet.currency).thenReturn(CryptoCurrency.xmr);
    when(() => balanceViewModel.wallet).thenReturn(wallet);
    when(() => balanceViewModel.displayMode).thenReturn(BalanceDisplayMode.displayableBalance);
    when(() => balanceViewModel.isFiatDisabled).thenReturn(false);
  });

  TransactionListItem itemFor(
    TransactionDirection direction, {
    bool isPending = false,
    Map<String, dynamic> additionalInfo = const {},
  }) =>
      TransactionListItem(
        transaction: _FakeTransactionInfo(
          direction: direction,
          isPending: isPending,
          additionalInfo: additionalInfo,
        ),
        balanceViewModel: balanceViewModel,
        appStore: appStore,
        key: const ValueKey("tx1"),
      );

  void hideAmounts() =>
      when(() => balanceViewModel.displayMode).thenReturn(BalanceDisplayMode.hiddenBalance);

  group("noteTitle", () {
    test("is the note once the transaction is confirmed", () {
      final received = itemFor(TransactionDirection.incoming);
      final sent = itemFor(TransactionDirection.outgoing);

      expect(received.noteTitle("Friday dinner"), "Friday dinner");
      expect(sent.noteTitle("VPN Subscription"), "VPN Subscription");
      expect(received.formattedTitle, S.current.received);
      expect(sent.formattedTitle, S.current.sent);
    });

    test("is empty while the transaction confirms", () {
      final item = itemFor(TransactionDirection.outgoing, isPending: true);

      expect(item.noteTitle("VPN Subscription"), isEmpty);
      expect(item.formattedTitle, startsWith(S.current.sending));
    });

    test("is empty while amounts are hidden", () {
      hideAmounts();
      final item = itemFor(TransactionDirection.incoming);

      expect(item.noteTitle("Friday dinner"), isEmpty);
    });

    test("puts a multi-line note on one line and ignores a blank one", () {
      final item = itemFor(TransactionDirection.outgoing);

      expect(item.noteTitle(" Rent\n\nUtilities "), "Rent Utilities");
      expect(item.noteTitle(" \n "), isEmpty);
    });

    test("is empty for shielding and migration transactions", () {
      final shielding =
          itemFor(TransactionDirection.outgoing, additionalInfo: {"isAutoShield": true});
      final migration =
          itemFor(TransactionDirection.outgoing, additionalInfo: {"isIronwoodMigration": true});

      expect(shielding.noteTitle("Note"), isEmpty);
      expect(shielding.formattedTitle, S.current.shielding);
      expect(migration.noteTitle("Note"), isEmpty);
    });
  });

  group("formattedFiatAmount", () {
    late _MockSettingsStore settingsStore;
    late _MockFiatConversionStore fiatConversionStore;

    setUp(() {
      settingsStore = _MockSettingsStore();
      when(() => settingsStore.languageCode).thenReturn("en");
      when(() => settingsStore.fiatCurrency).thenReturn(FiatCurrency.usd);
      when(() => settingsStore.showFiatIsoCode).thenReturn(true);
      when(() => settingsStore.fiatValueMode).thenReturn(FiatValueMode.historical);
      when(() => appStore.settingsStore).thenReturn(settingsStore);

      fiatConversionStore = _MockFiatConversionStore();
      when(() => fiatConversionStore.prices)
          .thenReturn(ObservableMap.of({CryptoCurrency.xmr: 400.0}));
      when(
        () => fiatConversionStore.historicalPrice(
          CryptoCurrency.xmr,
          DateTime.utc(2026, 11, 19, 16, 15),
        ),
      ).thenReturn(150);
      when(() => balanceViewModel.fiatConversionStore).thenReturn(fiatConversionStore);
    });

    test("is the value at the time of the transaction", () {
      expect(itemFor(TransactionDirection.incoming).formattedFiatAmount, contains("18.60"));
    });

    test("is the value of today when that is set as the default", () {
      when(() => settingsStore.fiatValueMode).thenReturn(FiatValueMode.current);

      expect(itemFor(TransactionDirection.incoming).formattedFiatAmount, contains("49.60"));
    });

    test("is empty as long as the price at the time of the transaction is not known", () {
      when(
        () => fiatConversionStore.historicalPrice(
          CryptoCurrency.xmr,
          DateTime.utc(2026, 11, 19, 16, 15),
        ),
      ).thenReturn(null);

      expect(itemFor(TransactionDirection.incoming).formattedFiatAmount, isEmpty);
    });

    test("is empty when the price of today is missing", () {
      when(() => settingsStore.fiatValueMode).thenReturn(FiatValueMode.current);
      when(() => fiatConversionStore.prices)
          .thenReturn(ObservableMap.of({CryptoCurrency.xmr: 0.0}));

      expect(itemFor(TransactionDirection.incoming).formattedFiatAmount, isEmpty);
    });
  });
}
