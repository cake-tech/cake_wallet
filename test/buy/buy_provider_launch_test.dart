import "dart:async";

import "package:cake_wallet/buy/buy_provider.dart";
import "package:cake_wallet/buy/buy_quote.dart";
import "package:cake_wallet/buy/buy_sell_exceptions.dart";
import "package:cake_wallet/buy/dfx/dfx_buy_provider.dart";
import "package:cake_wallet/buy/kryptonim/kryptonim.dart";
import "package:cake_wallet/buy/moonpay/moonpay_provider.dart";
import "package:cake_wallet/buy/onramper/onramper_buy_provider.dart";
import "package:cake_wallet/buy/payment_method.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/src/widgets/alert_with_one_action.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/themes/theme_classes/dark_theme.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:url_launcher_platform_interface/link.dart";
import "package:url_launcher_platform_interface/url_launcher_platform_interface.dart";

const _address = "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq";

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockThemeStore extends Mock implements ThemeStore {}

class _DFX extends DFXBuyProvider {
  _DFX({required super.wallet});

  @override
  Future<String> auth(String walletAddress) async => "token";
}

class _MoonPay extends MoonPayProvider {
  _MoonPay({required super.appStore, required super.wallet});

  @override
  Future<String> getMoonpaySignedQuery(String query) async =>
      "https://buy.moonpay.com$query&signature=signed";
}

class _OnRamper extends OnRamperBuyProvider {
  _OnRamper({required super.wallet});

  @override
  Future<Map<String, String>> getOnramperSignatureParams(Map<String, String> fields) async =>
      {"signature": "signed"};
}

/// A phone that says it can't open links, as an iPhone does when its default browser isn't Safari
/// and the app doesn't list `https` in `LSApplicationQueriesSchemes`.
class _Phone extends UrlLauncherPlatform {
  _Phone({required this.opensLinks});

  final bool opensLinks;
  final List<(String, PreferredLaunchMode)> opened = [];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => false;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (opensLinks) {
      opened.add((Uri.parse(url).host, options.mode));
    }
    return opensLinks;
  }
}

void main() {
  final wallet = _MockWallet();
  final appStore = _MockAppStore();
  final settingsStore = _MockSettingsStore();
  final themeStore = _MockThemeStore();

  setUp(() {
    S.current = const S();
    when(() => wallet.type).thenReturn(WalletType.bitcoin);
    when(() => wallet.isHardwareWallet).thenReturn(false);
    when(() => appStore.settingsStore).thenReturn(settingsStore);
    when(() => appStore.themeStore).thenReturn(themeStore);
    when(() => settingsStore.languageCode).thenReturn("en");
    when(() => themeStore.currentTheme).thenReturn(DarkTheme());
  });

  _Phone usePhone({required bool opensLinks}) {
    final original = UrlLauncherPlatform.instance;
    final phone = _Phone(opensLinks: opensLinks);
    UrlLauncherPlatform.instance = phone;
    addTearDown(() => UrlLauncherPlatform.instance = original);
    return phone;
  }

  /// Continues to [provider] and returns the launch failure it left to the buy page, if any.
  Future<BuySellLaunchException?> buy(WidgetTester tester, BuyProvider provider) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: Builder(
          builder: (builderContext) {
            context = builderContext;
            return const SizedBox();
          },
        ),
      ),
    );
    final quote = Quote(
      rate: 1,
      feeAmount: 0,
      networkFee: 0,
      transactionFee: 0,
      payout: 1,
      provider: provider,
      paymentType: PaymentType.creditCard,
      recommendations: [],
      rampId: "ramp",
    )
      ..setFiatCurrency = FiatCurrency.eur
      ..setCryptoCurrency = CryptoCurrency.btc;

    BuySellLaunchException? error;
    Future<void> launch() async {
      try {
        await provider.launchProvider(
          context: context,
          quote: quote,
          amount: 100,
          isBuyAction: true,
          cryptoCurrencyAddress: _address,
        );
      } on BuySellLaunchException catch (thrown) {
        error = thrown;
      }
    }

    // Not awaited, as a shown error only completes it once closed.
    unawaited(launch());
    await tester.pumpAndSettle();
    return error;
  }

  final providers = <String, (BuyProvider Function(), String)>{
    "DFX": (() => _DFX(wallet: wallet), "app.dfx.swiss"),
    "Kryptonim": (() => KryptonimBuyProvider(wallet: wallet), "buy.kryptonim.com"),
    "MoonPay": (() => _MoonPay(appStore: appStore, wallet: wallet), "buy.moonpay.com"),
    "Onramper": (() => _OnRamper(wallet: wallet), "buy.onramper.com"),
  };

  for (final MapEntry(key: name, value: (create, host)) in providers.entries) {
    testWidgets("$name opens the browser when the phone says it can't", (tester) async {
      final phone = usePhone(opensLinks: true);

      await buy(tester, create());

      expect(phone.opened, [(host, PreferredLaunchMode.externalApplication)]);
      expect(find.byType(AlertWithOneAction), findsNothing);
    });

    testWidgets("$name reports a link that couldn't be opened", (tester) async {
      usePhone(opensLinks: false);

      final error = await buy(tester, create());

      if (name == "Onramper") {
        // Shown by the buy page.
        expect(error, isNotNull);
      } else {
        expect(find.byType(AlertWithOneAction), findsOneWidget);
        expect(find.textContaining("Could not launch URL"), findsOneWidget);
      }
    });
  }
}
