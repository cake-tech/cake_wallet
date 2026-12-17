import "package:bloc_test/bloc_test.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/locales/locale.dart";
import "package:cake_wallet/new-ui/pages/addresses_page.dart";
import "package:cake_wallet/new-ui/viewmodels/addresses/addresses_bloc.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cw_core/address_entry.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockAddressesBloc extends MockBloc<AddressesEvent, AddressesState>
    implements AddressesBloc {}

Future<void> _tapAdd(WidgetTester tester, {required bool isPastGap}) async {
  getIt.registerSingleton(ThemeStore());
  addTearDown(() => getIt.unregister<ThemeStore>());
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final bloc = _MockAddressesBloc();
  whenListen(
    bloc,
    const Stream<AddressesState>.empty(),
    initialState: const AddressesLoaded(
      groups: [
        AddressGroup(entries: [AddressEntry(address: "address")]),
      ],
      activeAddress: "address",
      searchTerm: "",
      showHidden: false,
    ),
  );
  when(() => bloc.presentation).thenAnswer((_) => const Stream.empty());
  when(() => bloc.isClosed).thenReturn(false);
  when(() => bloc.showHidden).thenReturn(false);
  when(() => bloc.showsAccountHeader).thenReturn(false);
  when(() => bloc.showAddManualAddresses).thenReturn(true);
  when(() => bloc.hasNativeAccounts).thenReturn(false);
  when(() => bloc.canGenerateAddresses).thenReturn(true);
  when(() => bloc.canHide).thenReturn(true);
  when(() => bloc.walletType).thenReturn(WalletType.dogecoin);
  when(() => bloc.isNextAddressPastGap).thenReturn(isPastGap);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: localizationDelegates,
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(body: AddressesPage(bloc: bloc)),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(S.current.add_address));
  await tester.pumpAndSettle();
}

void main() {
  final warning = find.byWidgetPredicate(
    (widget) => widget is Text && widget.data == S.current.rotate_address_gap_warning,
  );
  final labelField = find.byWidgetPredicate(
    (widget) => widget is EditableText && widget.focusNode.hasFocus,
  );

  testWidgets("adding an address a restore still finds goes straight to the label", (tester) async {
    await _tapAdd(tester, isPastGap: false);

    expect(warning, findsNothing);
    expect(labelField, findsOneWidget);
  });

  testWidgets("adding one past the gap asks first", (tester) async {
    await _tapAdd(tester, isPastGap: true);

    expect(warning, findsOneWidget);
    expect(labelField, findsNothing);

    await tester.tap(find.text(S.current.continue_text));
    await tester.pumpAndSettle();

    expect(labelField, findsOneWidget);
  });

  testWidgets("Cancel adds nothing", (tester) async {
    await _tapAdd(tester, isPastGap: true);

    await tester.tap(find.text(S.current.cancel));
    await tester.pumpAndSettle();

    expect(warning, findsNothing);
    expect(labelField, findsNothing);
  });
}
