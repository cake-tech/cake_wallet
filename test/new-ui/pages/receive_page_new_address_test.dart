import "package:bloc_test/bloc_test.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/pages/receive_page.dart";
import "package:cake_wallet/new-ui/viewmodels/receive/receive_bloc.dart";
import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cw_core/address_entry.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/receive_page_option.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockReceiveBloc extends MockBloc<ReceiveEvent, ReceiveState> implements ReceiveBloc {}

class _FakeMoneySettingsCubit extends Cubit<MoneySettingsState> implements MoneySettingsCubit {
  _FakeMoneySettingsCubit()
    : super(
        const MoneySettingsState(
          bitcoinAmountDisplayMode: BitcoinAmountDisplayMode.bitcoin,
          displayMode: BalanceDisplayMode.fullBalance,
        ),
      );
}

const _type = ReceivePageOption.mainnet;

Future<_MockReceiveBloc> _tapNewAddress(WidgetTester tester, {required bool isPastGap}) async {
  SharedPreferences.setMockInitialValues({});
  getIt.registerSingleton(ThemeStore());
  addTearDown(() => getIt.unregister<ThemeStore>());
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final bloc = _MockReceiveBloc();
  whenListen(
    bloc,
    const Stream<ReceiveState>.empty(),
    initialState: ReceiveLoaded(
      addressType: _type,
      addressEntry: const AddressEntry(address: "address"),
      hasAddressList: true,
      hasAddressRotation: true,
      cryptoCurrency: CryptoCurrency.doge,
      fiatCurrency: null,
      requestedAmount: null,
      requestedFiat: null,
      fiatEquivalent: null,
      lightningMemo: "",
      isInfoboxDismissed: true,
      isFetchingInvoice: false,
      isSwitchingCurrency: false,
      isRotatingAddress: false,
      paymentUri: BitcoinURI(amount: "", address: "address"),
    ),
  );
  when(() => bloc.presentation).thenAnswer((_) => const Stream.empty());
  when(() => bloc.isClosed).thenReturn(false);
  when(() => bloc.addressTypeOptions).thenReturn([_type]);
  when(() => bloc.receivableTokens).thenReturn([]);
  when(() => bloc.walletType).thenReturn(WalletType.dogecoin);
  when(() => bloc.canGenerateAddresses).thenReturn(true);
  when(() => bloc.autoGenerateSubaddressStatus).thenReturn(AutoGenerateSubaddressStatus.enabled);
  when(() => bloc.qrEmbeddedIcon(any())).thenReturn("assets/images/doge_icon.svg");
  when(() => bloc.selectedToken(any())).thenReturn(null);
  when(() => bloc.isNextAddressPastGap(_type)).thenReturn(isPastGap);
  when(() => bloc.autoGeneratesAddresses(_type)).thenReturn(true);

  final settings = _FakeMoneySettingsCubit();
  addTearDown(settings.close);
  await tester.pumpWidget(
    BlocProvider<MoneySettingsCubit>.value(
      value: settings,
      child: BaseUnitScope(
        child: MaterialApp(
          localizationsDelegates: localizationDelegates,
          supportedLocales: S.delegate.supportedLocales,
          home: Scaffold(body: ReceivePage(bloc: bloc)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel(S.current.rotate_address));
  await tester.pumpAndSettle();
  return bloc;
}

void main() {
  setUpAll(() {
    registerFallbackValue(const AddressRotated());
    registerFallbackValue(
      ReceiveLoaded(
        addressType: _type,
        addressEntry: const AddressEntry(address: "fallback"),
        hasAddressList: false,
        hasAddressRotation: false,
        cryptoCurrency: CryptoCurrency.doge,
        fiatCurrency: null,
        requestedAmount: null,
        requestedFiat: null,
        fiatEquivalent: null,
        lightningMemo: "",
        isInfoboxDismissed: true,
        isFetchingInvoice: false,
        isSwitchingCurrency: false,
        isRotatingAddress: false,
        paymentUri: BitcoinURI(amount: "", address: "fallback"),
      ),
    );
  });

  testWidgets("an address a restore still finds comes without a question", (tester) async {
    final bloc = await _tapNewAddress(tester, isPastGap: false);

    expect(find.text(S.current.rotate_address_gap_warning), findsNothing);
    verify(() => bloc.add(any(that: isA<AddressRotated>()))).called(1);
  });

  testWidgets("one past the gap comes only after Continue", (tester) async {
    final bloc = await _tapNewAddress(tester, isPastGap: true);

    expect(find.text(S.current.rotate_address_gap_warning), findsOneWidget);
    verifyNever(() => bloc.add(any(that: isA<AddressRotated>())));

    await tester.tap(find.text(S.current.continue_text));
    await tester.pumpAndSettle();

    verify(() => bloc.add(any(that: isA<AddressRotated>()))).called(1);
  });

  for (final dismiss in ["Cancel", "a tap outside"]) {
    testWidgets("$dismiss keeps the address on screen", (tester) async {
      final bloc = await _tapNewAddress(tester, isPastGap: true);

      if (dismiss == "Cancel") {
        await tester.tap(find.text(S.current.cancel));
      } else {
        await tester.tapAt(const Offset(10, 10));
      }
      await tester.pumpAndSettle();

      expect(find.text(S.current.rotate_address_gap_warning), findsNothing);
      verifyNever(() => bloc.add(any(that: isA<AddressRotated>())));
    });
  }
}
