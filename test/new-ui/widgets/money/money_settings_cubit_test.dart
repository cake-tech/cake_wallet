import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

class _FakeSettingsStore extends Fake implements SettingsStore {
  final isoCode = Observable(false);

  @override
  BitcoinAmountDisplayMode get displayAmountsInSatoshi => BitcoinAmountDisplayMode.bitcoin;

  @override
  BalanceDisplayMode get balanceDisplayMode => BalanceDisplayMode.availableBalance;

  @override
  bool get showFiatIsoCode => isoCode.value;
}

const _symbols = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
  displayMode: BalanceDisplayMode.availableBalance,
);

void main() {
  test("follows the currency format setting", () {
    final settingsStore = _FakeSettingsStore();
    final cubit = MoneySettingsCubit(settingsStore);
    addTearDown(cubit.close);
    expect(cubit.state.showFiatIsoCode, isFalse);

    runInAction(() => settingsStore.isoCode.value = true);

    expect(cubit.state.showFiatIsoCode, isTrue);
  });

  group("MoneySettingsState", () {
    final codes = _symbols.copyWith(showFiatIsoCode: true);

    test("shows a fiat currency by its symbol, or by its code in that format", () {
      expect(_symbols.getSymbol(FiatCurrency.usd), r"$");
      expect(_symbols.getSymbol(FiatCurrency.usd, overrideSettings: true), r"$");
      expect(codes.getSymbol(FiatCurrency.usd), "USD");
    });

    test("places fiat signs the way FiatCurrency does for the chosen format", () {
      for (final currency in FiatCurrency.all) {
        for (final state in [_symbols, codes]) {
          final isoCode = state.showFiatIsoCode;

          expect(
            state.symbolAfterAmount(currency),
            currency.signAfterAmountFor(isoCode: isoCode),
            reason: "${currency.title} $isoCode",
          );
          expect(
            state.symbolTouchesAmount(currency),
            currency.signTouchesAmountFor(isoCode: isoCode),
            reason: "${currency.title} $isoCode",
          );
        }
      }
    });

    test("keeps a crypto symbol after the amount, spaced from it", () {
      for (final state in [_symbols, codes]) {
        expect(state.symbolAfterAmount(CryptoCurrency.btc), isTrue);
        expect(state.symbolTouchesAmount(CryptoCurrency.btc), isFalse);
      }
    });
  });
}
