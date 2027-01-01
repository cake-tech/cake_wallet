import "dart:async";

import "package:cake_wallet/core/execution_state.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/backup/backup_page.dart";
import "package:cake_wallet/src/screens/seed/wallet_seed_page.dart";
import "package:cake_wallet/src/screens/setup_2fa/setup_2fa_qr_page.dart";
import "package:cake_wallet/src/screens/transaction_details/standart_list_item.dart";
import "package:cake_wallet/src/screens/wallet_keys/wallet_keys_page.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/themes/theme_classes/dark_theme.dart";
import "package:cake_wallet/view_model/backup_view_model.dart";
import "package:cake_wallet/view_model/set_up_2fa_viewmodel.dart";
import "package:cake_wallet/view_model/wallet_keys_view_model.dart";
import "package:cake_wallet/view_model/wallet_seed_view_model.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" show ObservableList;
import "package:mocktail/mocktail.dart";

const _secret = "example secret";

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockThemeStore extends Mock implements ThemeStore {}

class _MockSeedViewModel extends Mock implements WalletSeedViewModel {}

class _MockKeysViewModel extends Mock implements WalletKeysViewModel {}

class _MockBackupViewModel extends Mock implements BackupViewModel {}

class _MockSetup2FAViewModel extends Mock implements Setup2FAViewModel {}

Widget _seedPage() {
  final viewModel = _MockSeedViewModel();
  when(() => viewModel.walletType).thenReturn(WalletType.monero);
  when(() => viewModel.name).thenReturn("wallet");
  when(() => viewModel.seed).thenReturn(_secret);
  when(() => viewModel.seedSplit).thenReturn(_secret.split(" "));
  return WalletSeedPage(viewModel, isNewWalletCreated: true);
}

Widget _keysPage() {
  final viewModel = _MockKeysViewModel();
  when(() => viewModel.title).thenReturn("keys");
  when(
    () => viewModel.items,
  ).thenReturn(ObservableList.of([StandartListItem(title: "key", value: _secret)]));
  when(() => viewModel.isBitcoin).thenReturn(false);
  when(() => viewModel.isLegacySeedOnly).thenReturn(false);
  when(() => viewModel.seedSplit).thenReturn([]);
  when(() => viewModel.legacySeedSplit).thenReturn([]);
  return WalletKeysPage(viewModel);
}

Widget _backupPage() {
  final viewModel = _MockBackupViewModel();
  when(() => viewModel.backupPassword).thenReturn(_secret);
  when(() => viewModel.state).thenReturn(InitialExecutionState());
  return BackupPage(viewModel);
}

Widget _setup2FAPage() {
  final viewModel = _MockSetup2FAViewModel();
  when(() => viewModel.totpSecretKey).thenReturn(_secret);
  when(() => viewModel.totpVersionOneLink).thenReturn(_secret);
  return Setup2FAQRPage(setup2FAViewModel: viewModel);
}

void main() {
  setUpAll(() async {
    await S.delegate.load(const Locale("en"));
    final settings = _MockSettingsStore();
    final themes = _MockThemeStore();
    when(() => settings.backgroundImage).thenReturn("");
    when(() => themes.currentTheme).thenReturn(DarkTheme());
    getIt
      ..registerSingleton<SettingsStore>(settings)
      ..registerSingleton<ThemeStore>(themes);
  });

  tearDownAll(getIt.reset);

  final copyImages = find.byWidgetPredicate(
    (widget) =>
        widget is Image &&
        widget.image is AssetImage &&
        (widget.image as AssetImage).assetName == "assets/images/copy_content.png",
  );
  final expiry = find.textContaining("It will be cleared in 60 seconds");

  Future<void> pumpFor(WidgetTester tester, Duration duration) async {
    for (var i = 0; i < duration.inMilliseconds; i += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openAndCopy(WidgetTester tester, Widget page, Finder copyButton) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: DarkTheme().themeData,
        locale: const Locale("en"),
        localizationsDelegates: localizationDelegates,
        supportedLocales: S.delegate.supportedLocales,
        home: const Text("settings"),
        onGenerateRoute: (settings) =>
            MaterialPageRoute<void>(builder: (_) => Text("${settings.name}")),
      ),
    );
    final navigator = Navigator.of(tester.element(find.text("settings")));
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => page)));
    await tester.pumpAndSettle();
    await tester.tap(copyButton);
    await pumpFor(tester, const Duration(milliseconds: 1500));
  }

  for (final (name, page, copyButton) in [
    ("seed", _seedPage, find.byKey(const ValueKey("wallet_seed_page_copy_seeds_button_key"))),
    ("keys", _keysPage, find.byIcon(Icons.copy)),
    ("backup", _backupPage, find.text(_secret)),
    ("2FA (secret)", _setup2FAPage, copyImages.first),
    ("2FA (link)", _setup2FAPage, copyImages.last),
  ]) {
    testWidgets("the $name page says when the copy is cleared", (tester) async {
      await openAndCopy(tester, page(), copyButton);
      expect(expiry, findsOneWidget);
      await pumpFor(tester, const Duration(seconds: 60));
    });
  }

  testWidgets("Back works around the toast", (tester) async {
    await openAndCopy(tester, _setup2FAPage(), copyImages.first);
    await tester.tap(find.byIcon(CupertinoIcons.back));
    await pumpFor(tester, const Duration(milliseconds: 1200));
    expect(expiry, findsNothing);

    await tester.tap(find.byIcon(CupertinoIcons.back));
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.byType(Setup2FAQRPage), findsNothing);
    await pumpFor(tester, const Duration(seconds: 60));
  });

  testWidgets("Continue replaces the 2FA page while the toast is showing", (tester) async {
    await openAndCopy(tester, _setup2FAPage(), copyImages.first);
    expect(expiry, findsOneWidget);
    await tester.tap(find.text(S.current.continue_text));
    await pumpFor(tester, const Duration(seconds: 1));

    Navigator.of(tester.element(find.text(Routes.totpAuthCodePage))).pop();
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.text("settings"), findsOneWidget);
    await pumpFor(tester, const Duration(seconds: 60));
  });
}
