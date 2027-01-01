import "dart:io";

import "package:cake_wallet/core/address_resolver/address_resolver_service.dart";
import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/src/screens/settings/domain_lookups_page.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/themes/theme_classes/dark_theme.dart";
import "package:cake_wallet/view_model/settings/connection_sync_view_model.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

void main() {
  setUpAll(() async {
    final font = File("assets/fonts/WixMadeforText-Regular.ttf").readAsBytesSync();
    await (FontLoader(
      "Wix Madefor Text",
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  late _MockSettingsStore settingsStore;
  late ConnectionSyncViewModel viewModel;

  setUp(() {
    settingsStore = _MockSettingsStore();
    getIt.registerSingleton<ThemeStore>(ThemeStore());
    getIt.registerSingleton<SettingsStore>(settingsStore);
    addTearDown(getIt.reset);
    when(() => settingsStore.backgroundImage).thenReturn("");
    when(() => settingsStore.lookupsTwitter).thenReturn(true);
    when(() => settingsStore.lookupsMastodon).thenReturn(true);
    when(() => settingsStore.lookupsNostr).thenReturn(true);
    when(() => settingsStore.lookupsENS).thenReturn(true);
    when(() => settingsStore.lookupsUnstoppableDomains).thenReturn(true);
    when(() => settingsStore.lookupsFio).thenReturn(true);
    when(() => settingsStore.lookupsOpenAlias).thenReturn(true);
    when(() => settingsStore.lookupsBip353).thenReturn(true);
    when(() => settingsStore.lookupsWellKnown).thenReturn(true);
    when(() => settingsStore.lookupsLNUrl).thenReturn(true);
    when(() => settingsStore.lookupsZcashNames).thenReturn(true);
    when(() => settingsStore.lookupsZcashAddress).thenReturn(true);
    when(() => settingsStore.lookupsZanoAlias).thenReturn(true);
    when(() => settingsStore.lookupsYatService).thenReturn(true);
    when(() => settingsStore.lookupsThorChain).thenReturn(false);

    viewModel = ConnectionSyncViewModel(settingsStore, _MockWallet());
  });

  Future<void> pumpPage(WidgetTester tester, {Locale locale = const Locale("en")}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 1500);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        theme: DarkTheme().themeData,
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: DomainLookupsPage(viewModel),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets("shows every supported source once, under its category", (tester) async {
    await pumpPage(tester);

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final headings = {
      AddressSourceCategory.social: top("Social Profile"),
      AddressSourceCategory.cryptoDomain: top("Crypto Domain Platforms"),
      AddressSourceCategory.traditionalDomain: top("Traditional Domains"),
      AddressSourceCategory.other: top("Other"),
    };

    for (final source in AddressResolverService.supportedSources) {
      final row = find.text(source.label);
      expect(row, findsOneWidget, reason: source.name);

      final headingAbove = headings.entries.lastWhere(
        (heading) => heading.value < top(source.label),
      );
      expect(headingAbove.key, source.category, reason: source.name);
    }
  });

  testWidgets("select all and unselect all change every source", (tester) async {
    await pumpPage(tester);

    for (final (label, value) in [("Select all", true), ("Unselect all", false)]) {
      await tester.tap(find.text(label));

      verify(() => settingsStore.lookupsTwitter = value).called(1);
      verify(() => settingsStore.lookupsMastodon = value).called(1);
      verify(() => settingsStore.lookupsNostr = value).called(1);
      verify(() => settingsStore.lookupsENS = value).called(1);
      verify(() => settingsStore.lookupsUnstoppableDomains = value).called(1);
      verify(() => settingsStore.lookupsFio = value).called(1);
      verify(() => settingsStore.lookupsOpenAlias = value).called(1);
      verify(() => settingsStore.lookupsBip353 = value).called(1);
      verify(() => settingsStore.lookupsWellKnown = value).called(1);
      verify(() => settingsStore.lookupsLNUrl = value).called(1);
      verify(() => settingsStore.lookupsZcashNames = value).called(1);
      verify(() => settingsStore.lookupsZcashAddress = value).called(1);
      verify(() => settingsStore.lookupsZanoAlias = value).called(1);
      verify(() => settingsStore.lookupsYatService = value).called(1);
      verify(() => settingsStore.lookupsThorChain = value).called(1);
    }
  });

  testWidgets("lays out in every language", (tester) async {
    for (final locale in S.delegate.supportedLocales) {
      final overflows = <String>[];
      final onError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains("overflowed")) overflows.add("$details");
      };
      await pumpPage(tester, locale: locale);
      FlutterError.onError = onError;
      expect(overflows, isEmpty, reason: "$locale");
    }
  });
}
