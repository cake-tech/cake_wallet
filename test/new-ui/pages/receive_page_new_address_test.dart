import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/pages/receive_page.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cake_wallet/view_model/dashboard/receive_option_view_model.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_list_item.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/receive_page_option.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _AddressList extends Mock implements WalletAddressListViewModel {}

class _ReceiveOptions extends Mock implements ReceiveOptionViewModel {}

class _Dashboard extends Mock implements DashboardViewModel {}

class _Settings extends Mock implements SettingsStore {}

class _Wallet extends Mock implements WalletBase {}

class _WalletInfo extends Mock implements WalletInfo {}

Future<_AddressList> _openReceive(WidgetTester tester, {required bool isBeyondGap}) async {
  SharedPreferences.setMockInitialValues({});
  getIt.registerSingleton(ThemeStore());
  addTearDown(() => getIt.unregister<ThemeStore>());
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final addresses = _AddressList();
  final options = _ReceiveOptions();
  final dashboard = _Dashboard();
  final settings = _Settings();
  final wallet = _Wallet();
  final info = _WalletInfo();
  when(() => addresses.wallet).thenReturn(wallet);
  when(() => wallet.type).thenReturn(WalletType.dogecoin);
  when(() => wallet.walletInfo).thenReturn(info);
  when(() => info.receiveInfoboxDismissed).thenReturn(true);
  when(() => addresses.type).thenReturn(WalletType.dogecoin);
  when(() => addresses.uri).thenReturn(BitcoinURI(amount: "", address: "address"));
  when(
    () => addresses.forceRecomputeItems,
  ).thenReturn([WalletAddressListItem(address: "address", isPrimary: true, name: "")]);
  when(() => addresses.tokenCurrencies).thenReturn([]);
  when(() => addresses.tokenCurrency).thenReturn(null);
  when(() => addresses.displayAmount).thenReturn("");
  when(() => addresses.cryptoCurrencySymbol).thenReturn("DOGE");
  when(() => addresses.isFiatDisabled).thenReturn(true);
  when(() => addresses.hasAddressRotation).thenReturn(true);
  when(() => addresses.isRotatingAddress).thenReturn(false);
  when(() => addresses.isNewAddressBeyondGap).thenReturn(isBeyondGap);
  when(addresses.rotateAddress).thenAnswer((_) async {});
  when(() => addresses.hasAddressList).thenReturn(true);
  when(() => addresses.hasPayjoin).thenReturn(false);
  when(() => addresses.qrImage).thenReturn("assets/images/doge_icon.svg");
  when(() => addresses.isLightning).thenReturn(false);
  when(() => options.options).thenReturn([ReceivePageOption.mainnet]);
  when(() => options.selectedReceiveOption).thenReturn(ReceivePageOption.mainnet);
  when(() => dashboard.type).thenReturn(WalletType.dogecoin);
  when(() => dashboard.settingsStore).thenReturn(settings);
  when(() => settings.usePayjoin).thenReturn(false);
  when(
    () => settings.autoGenerateSubaddressStatus,
  ).thenReturn(AutoGenerateSubaddressStatus.enabled);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: NewReceivePage(
          addressListViewModel: addresses,
          receiveOptionViewModel: options,
          dashboardViewModel: dashboard,
          lightningMode: false,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel(S.current.rotate_address));
  await tester.pumpAndSettle();

  return addresses;
}

void main() {
  testWidgets("a new address inside the gap comes without a question", (tester) async {
    final addresses = await _openReceive(tester, isBeyondGap: false);

    expect(find.text(S.current.rotate_address_gap_warning), findsNothing);
    verify(addresses.rotateAddress).called(1);
  });

  testWidgets("a new address beyond the gap comes after the warning is accepted", (tester) async {
    final addresses = await _openReceive(tester, isBeyondGap: true);

    expect(find.text(S.current.rotate_address_gap_warning), findsOneWidget);
    verifyNever(addresses.rotateAddress);

    await tester.tap(find.text(S.current.continue_text));
    await tester.pumpAndSettle();

    expect(find.text(S.current.rotate_address_gap_warning), findsNothing);
    verify(addresses.rotateAddress).called(1);
  });

  for (final dismiss in ["Cancel", "a tap outside"]) {
    testWidgets("$dismiss keeps the address when the warning shows", (tester) async {
      final addresses = await _openReceive(tester, isBeyondGap: true);

      if (dismiss == "Cancel") {
        await tester.tap(find.text(S.current.cancel));
      } else {
        await tester.tapAt(const Offset(10, 10));
      }
      await tester.pumpAndSettle();

      expect(find.text(S.current.rotate_address_gap_warning), findsNothing);
      verifyNever(addresses.rotateAddress);
    });
  }
}
