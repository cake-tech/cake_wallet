import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";

class FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  FakeMoneySettingsCubit(super.initialState);

  void setState(MoneySettingsState state) => emit(state);
}

/// Visible, BTC shown as bitcoin (not base unit).
const _visibleBtc = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
  displayMode: BalanceDisplayMode.fullBalance,
);

/// Hidden balance.
const _hiddenBtc = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
  displayMode: BalanceDisplayMode.hiddenBalance,
);

/// Visible, satoshi mode -> BTC/BTCLN use base unit.
const _sats = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.satoshi,
  displayMode: BalanceDisplayMode.fullBalance,
);

/// Visible, LN-only satoshi mode -> only BTCLN uses base unit.
const _lnSats = MoneySettingsState(
  bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.satoshiForLightning,
  displayMode: BalanceDisplayMode.fullBalance,
);

// --- Money fixtures --------------------------------------------------------
final _btc012 = Money.fromInt(12345678, CryptoCurrency.btc); // 0.12345678 BTC
final _btcTrailing = Money.fromInt(12000000, CryptoCurrency.btc); // 0.12 BTC
final _btcGrouping = Money.fromInt(123450000000, CryptoCurrency.btc); // 1234.5 BTC
final _xmrHalf = Money.fromInt(500000000000, CryptoCurrency.xmr); // 0.5 XMR
final _btclnAmount = Money.fromInt(12345678, CryptoCurrency.btcln); // 0.12345678 BTC (LN)
final _btcOneSat = Money.fromInt(1, CryptoCurrency.btc); // 0.00000001 BTC
final _btcThousandSats = Money.fromInt(1000, CryptoCurrency.btc); // 0.00001 BTC
final _btcSubSat = Money(BigInt.one, CryptoCurrency.btc, 9); // 0.000000001 BTC
final _btcNegativeSubSat = Money(BigInt.from(-1), CryptoCurrency.btc, 9); // -0.000000001 BTC

const _hidden = "●●●●●●";

Future<FakeMoneySettingsCubit> _pump(
    WidgetTester tester,
    Widget child,
    MoneySettingsState state,
    ) async {
  final cubit = FakeMoneySettingsCubit(state);
  addTearDown(cubit.close);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      home: BlocProvider<MoneySettingsCubit>.value(
        value: cubit,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
  return cubit;
}

void main() {
  group("hidden amount", () {
    testWidgets("isHiddenAmount:true hides even when state is visible", (tester) async {
      await _pump(tester, MoneyText(_btc012, isHiddenAmount: true), _visibleBtc);

      expect(find.text(_hidden), findsOneWidget);
      expect(find.text("0.12345678 BTC"), findsNothing);
    });

    testWidgets("isHiddenAmount:false overrides a hidden state", (tester) async {
      await _pump(tester, MoneyText(_btc012, isHiddenAmount: false), _hiddenBtc);

      expect(find.text("0.12345678 BTC"), findsOneWidget);
      expect(find.text(_hidden), findsNothing);
    });

    testWidgets("isHiddenAmount:null falls back to state.isHidden (hidden)", (tester) async {
      await _pump(tester, MoneyText(_btc012), _hiddenBtc);

      expect(find.text(_hidden), findsOneWidget);
    });

    testWidgets("isHiddenAmount:null falls back to state.isHidden (visible)", (tester) async {
      await _pump(tester, MoneyText(_btc012), _visibleBtc);

      expect(find.text("0.12345678 BTC"), findsOneWidget);
      expect(find.text(_hidden), findsNothing);
    });
  });

  group("symbol vs precision", () {
    testWidgets("showSymbol:true appends the currency symbol", (tester) async {
      await _pump(tester, MoneyText(_btc012), _visibleBtc);

      expect(find.text("0.12345678 BTC"), findsOneWidget);
    });

    testWidgets("showSymbol:false omits the currency symbol", (tester) async {
      await _pump(tester, MoneyText(_btc012, showSymbol: false), _visibleBtc);

      expect(find.text("0.12345678"), findsOneWidget);
      expect(find.text("0.12345678 BTC"), findsNothing);
    });
  });

  group("fiat currency", () {
    testWidgets("shows the sign the way FiatCurrency formats it", (tester) async {
      await _pump(tester, MoneyText(Money.parse("1234.5", FiatCurrency.eur)), _visibleBtc);

      expect(find.text("\u20661,234.5 €\u2069"), findsOneWidget);
      expect(find.textContaining("EUR"), findsNothing);
    });

    testWidgets("shows the code in front when the format is ISO codes", (tester) async {
      await _pump(
        tester,
        MoneyText(Money.parse("1234.5", FiatCurrency.eur)),
        _visibleBtc.copyWith(showFiatIsoCode: true),
      );

      expect(find.text("\u2066EUR 1,234.5\u2069"), findsOneWidget);
    });

    testWidgets("redraws when the currency format changes", (tester) async {
      final cubit = await _pump(
        tester,
        MoneyText(Money.parse("12.34", FiatCurrency.usd)),
        _visibleBtc,
      );
      expect(find.text("\u2066\$12.34\u2069"), findsOneWidget);

      cubit.setState(_visibleBtc.copyWith(showFiatIsoCode: true));
      await tester.pump();

      expect(find.text("\u2066USD 12.34\u2069"), findsOneWidget);
    });

    testWidgets("keeps < inside the amount", (tester) async {
      await _pump(
        tester,
        MoneyText(Money.parse("0.5", FiatCurrency.usd), fractionalDigits: 0),
        _visibleBtc,
      );

      expect(find.text("\u2066< \$1\u2069"), findsOneWidget);
    });
  });

  group("withSymbolPrefix", () {
    test("defaults to false on the constructor", () {
      expect(MoneyText(_btc012).withSymbolPrefix, false);
    });

    test("defaults to false via optional", () {
      expect((MoneyText.optional(_btc012) as MoneyText).withSymbolPrefix, false);
    });

    testWidgets("ignored when showSymbol is false", (tester) async {
      await _pump(
        tester,
        MoneyText(_btc012, showSymbol: false, withSymbolPrefix: true),
        _visibleBtc,
      );

      expect(find.text("0.12345678"), findsOneWidget);
      expect(find.text("BTC 0.12345678"), findsNothing);
      expect(find.text("0.12345678 BTC"), findsNothing);
    });

    testWidgets("prefixes the symbol before the amount", (tester) async {
      await _pump(tester, MoneyText(_btc012, withSymbolPrefix: true), _visibleBtc);

      expect(find.text("BTC 0.12345678"), findsOneWidget);
    });

    testWidgets("prefixed amount is still localized (en_US grouping)", (tester) async {
      await _pump(tester, MoneyText(_btcGrouping, withSymbolPrefix: true), _visibleBtc);

      expect(find.text("BTC 1,234.5"), findsOneWidget);
    });

    testWidgets("prefixed amount respects an explicit de_DE locale", (tester) async {
      await _pump(
        tester,
        MoneyText(_btcGrouping, withSymbolPrefix: true, locale: const Locale("de", "DE")),
        _visibleBtc,
      );

      expect(find.text("BTC 1.234,5"), findsOneWidget);
    });

    testWidgets("prefixes the base-unit ticker (sats)", (tester) async {
      await _pump(
        tester,
        MoneyText(_btc012, withSymbolPrefix: true, useBaseUnit: true),
        _visibleBtc,
      );

      expect(find.text("sats 12,345,678"), findsOneWidget);
    });
  });

  group("base unit (useBaseUnit)", () {
    testWidgets("explicit useBaseUnit:true renders sats", (tester) async {
      await _pump(tester, MoneyText(_btc012, useBaseUnit: true), _visibleBtc);

      // 12345678 sats, localized grouping applied by withLocalSeperator.
      expect(find.text("12,345,678 sats"), findsOneWidget);
    });

    testWidgets("explicit useBaseUnit:false overrides a satoshi state", (tester) async {
      await _pump(tester, MoneyText(_btc012, useBaseUnit: false), _sats);

      expect(find.text("0.12345678 BTC"), findsOneWidget);
    });

    testWidgets("useBaseUnit:null -> state decides (BTC in satoshi mode -> sats)", (tester) async {
      await _pump(tester, MoneyText(_btc012), _sats);

      expect(find.text("12,345,678 sats"), findsOneWidget);
    });

    testWidgets("useBaseUnit:null -> state decides (BTC in bitcoin mode -> BTC)", (tester) async {
      await _pump(tester, MoneyText(_btc012), _visibleBtc);

      expect(find.text("0.12345678 BTC"), findsOneWidget);
    });

    testWidgets("non-BTC currency ignores satoshi mode", (tester) async {
      await _pump(tester, MoneyText(_xmrHalf), _sats);

      expect(find.text("0.5 XMR"), findsOneWidget);
    });

    testWidgets("LN-satoshi mode makes BTCLN use base unit", (tester) async {
      await _pump(tester, MoneyText(_btclnAmount), _lnSats);

      expect(find.text("12,345,678 sats"), findsOneWidget);
    });

    testWidgets("LN-satoshi mode leaves plain BTC untouched", (tester) async {
      await _pump(tester, MoneyText(_btc012), _lnSats);

      expect(find.text("0.12345678 BTC"), findsOneWidget);
    });
  });

  group("fractionalDigits & trimZeros", () {
    testWidgets("fractionalDigits truncates (does not round)", (tester) async {
      await _pump(tester, MoneyText(_btc012, fractionalDigits: 2), _visibleBtc);

      // 0.12345678 truncated to 2 digits -> 0.12 (NOT 0.13).
      expect(find.text("0.12 BTC"), findsOneWidget);
    });

    testWidgets("trimZeros:true (default) removes trailing zeros", (tester) async {
      await _pump(tester, MoneyText(_btcTrailing), _visibleBtc);

      expect(find.text("0.12 BTC"), findsOneWidget);
    });

    testWidgets("trimZeros:false keeps trailing zeros", (tester) async {
      await _pump(tester, MoneyText(_btcTrailing, trimZeros: false), _visibleBtc);

      expect(find.text("0.12000000 BTC"), findsOneWidget);
    });
  });

  group("locale & separators", () {
    testWidgets('default locale (en_US) uses "," grouping and "." decimal', (tester) async {
      await _pump(tester, MoneyText(_btcGrouping), _visibleBtc);

      expect(find.text("1,234.5 BTC"), findsOneWidget);
    });

    testWidgets("explicit de_DE locale swaps grouping/decimal separators", (tester) async {
      await _pump(
        tester,
        MoneyText(_btcGrouping, locale: const Locale("de", "DE")),
        _visibleBtc,
      );

      expect(find.text("1.234,5 BTC"), findsOneWidget);
    });
  });

  group("withComparisonPrefix", () {
    test("defaults to true on the constructor", () {
      expect(MoneyText(_btc012).withComparisonPrefix, true);
    });

    test("defaults to true via optional", () {
      expect((MoneyText.optional(_btc012) as MoneyText).withComparisonPrefix, true);
    });

    testWidgets("prefixes sub-minimum amounts with <", (tester) async {
      await _pump(tester, MoneyText(_btcSubSat), _visibleBtc);

      expect(find.text("< 0.00000001 BTC"), findsOneWidget);
    });

    testWidgets("does not prefix the smallest displayable amount", (tester) async {
      await _pump(tester, MoneyText(_btcOneSat), _visibleBtc);

      expect(find.text("0.00000001 BTC"), findsOneWidget);
      expect(find.text("< 0.00000001 BTC"), findsNothing);
    });

    testWidgets("withComparisonPrefix:false shows the truncated amount", (tester) async {
      await _pump(tester, MoneyText(_btcSubSat, withComparisonPrefix: false), _visibleBtc);

      expect(find.text("0 BTC"), findsOneWidget);
      expect(find.text("< 0.00000001 BTC"), findsNothing);
    });

    testWidgets("negative sub-minimum amounts are treated symmetrically", (tester) async {
      await _pump(tester, MoneyText(_btcNegativeSubSat), _visibleBtc);

      expect(find.text("< -0.00000001 BTC"), findsOneWidget);
    });

    testWidgets("regular negative amounts are not prefixed", (tester) async {
      await _pump(tester, MoneyText(-_btcTrailing), _visibleBtc);

      expect(find.text("-0.12 BTC"), findsOneWidget);
      expect(find.text("< -0.00000001 BTC"), findsNothing);
    });

    testWidgets("zero is never prefixed", (tester) async {
      await _pump(tester, MoneyText(Money.zero(CryptoCurrency.btc)), _visibleBtc);

      expect(find.text("0 BTC"), findsOneWidget);
      expect(find.text("< 0 BTC"), findsNothing);
    });

    testWidgets("whole sats in base unit are not prefixed for small fractionalDigits",
        (tester) async {
      await _pump(
        tester,
        MoneyText(_btcThousandSats, useBaseUnit: true, fractionalDigits: 2),
        _visibleBtc,
      );

      expect(find.text("1,000 sats"), findsOneWidget);
      expect(find.text("< 1,000 sats"), findsNothing);
    });

    testWidgets("fractionalDigits above currency decimals still prefixes sub-decimal amounts",
        (tester) async {
      await _pump(tester, MoneyText(_btcSubSat, fractionalDigits: 12), _visibleBtc);

      expect(find.text("< 0.00000001 BTC"), findsOneWidget);
    });


    testWidgets("showSymbol:false suppresses the symbol on prefixed amounts", (tester) async {
      await _pump(
        tester,
        MoneyText(_btcSubSat, showSymbol: false, withSymbolPrefix: true),
        _visibleBtc,
      );

      expect(find.text("< 0.00000001"), findsOneWidget);
      expect(find.text("BTC < 0.00000001"), findsNothing);
    });

    testWidgets("base unit amounts are never prefixed", (tester) async {
      await _pump(tester, MoneyText(_btcSubSat, useBaseUnit: true), _visibleBtc);

      expect(find.text("0 sats"), findsOneWidget);
      expect(find.text("< 0 sats"), findsNothing);
    });
  });

  group("rebuild on cubit state change", () {
    testWidgets("re-renders when the settings state changes", (tester) async {
      final cubit = await _pump(tester, MoneyText(_btc012), _visibleBtc);
      expect(find.text("0.12345678 BTC"), findsOneWidget);

      cubit.setState(_hiddenBtc);
      await tester.pump();

      expect(find.text("0.12345678 BTC"), findsNothing);
      expect(find.text(_hidden), findsOneWidget);
    });
  });

  group("forwarding to the inner Text", () {
    testWidgets("passes through Text properties incl. semanticsIdentifier", (tester) async {
      await _pump(
        tester,
        MoneyText(
          _btc012,
          maxLines: 3,
          textAlign: TextAlign.right,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 42),
          semanticsIdentifier: "via-ctor",
        ),
        _visibleBtc,
      );

      final text = tester.widget<Text>(
        find.descendant(of: find.byType(MoneyText), matching: find.byType(Text)),
      );

      expect(text.maxLines, 3);
      expect(text.textAlign, TextAlign.right);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.style?.fontSize, 42);
      expect(text.semanticsIdentifier, "via-ctor");
    });
  });

  group("MoneyText.optional", () {
    test("returns SizedBox.shrink for a null amount", () {
      final widget = MoneyText.optional(null);

      expect(widget, isA<SizedBox>());
      final box = widget as SizedBox;
      expect(box.width, 0.0);
      expect(box.height, 0.0);
    });

    test("returns a MoneyText for a non-null amount", () {
      expect(MoneyText.optional(_btc012), isA<MoneyText>());
    });

    test("forwards money-specific parameters to MoneyText", () {
      final widget = MoneyText.optional(
        _btc012,
        showSymbol: false,
        fractionalDigits: 3,
        trimZeros: false,
        isHiddenAmount: true,
        useBaseUnit: true,
        withSymbolPrefix: true,
      ) as MoneyText;

      expect(widget.showSymbol, false);
      expect(widget.fractionalDigits, 3);
      expect(widget.trimZeros, false);
      expect(widget.isHiddenAmount, true);
      expect(widget.useBaseUnit, true);
      expect(widget.withSymbolPrefix, true);
    });

    testWidgets("renders identically to a direct MoneyText", (tester) async {
      await _pump(tester, MoneyText.optional(_btc012), _visibleBtc);

      expect(find.byType(MoneyText), findsOneWidget);
      expect(find.text("0.12345678 BTC"), findsOneWidget);
    });

    test(
      "forwards semanticsIdentifier to MoneyText",
          () {
        final widget = MoneyText.optional(_btc012, semanticsIdentifier: "sid") as MoneyText;

        expect(widget.semanticsIdentifier, "sid");
      },
    );
  });
}
