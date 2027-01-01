import "package:cake_wallet/cake_pay/src/services/cake_pay_service.dart";
import "package:cake_wallet/entities/country.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/cake_pay/cake_pay_cards_list_view_model.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";

class _MockCakePayService extends Mock implements CakePayService {}

class _MockSettingsStore extends Mock implements SettingsStore {}

void main() {
  late _MockCakePayService cakePayService;
  late _MockSettingsStore settingsStore;

  setUp(() {
    cakePayService = _MockCakePayService();
    settingsStore = _MockSettingsStore();
    when(() => cakePayService.isLogged()).thenAnswer((_) async => false);
    when(() => cakePayService.isUnderMaintenance()).thenAnswer((_) async => false);
    when(() => cakePayService.getVendors(
          page: any(named: "page"),
          countryCode: any(named: "countryCode"),
          search: any(named: "search"),
          giftCards: any(named: "giftCards"),
          prepaidCards: any(named: "prepaidCards"),
        )).thenAnswer((_) async => []);
    when(() => settingsStore.selectedCakePayCountry).thenReturn(Country.usa);
    when(() => settingsStore.fiatCurrency).thenReturn(FiatCurrency.usd);
    when(() => settingsStore.setCakePayDisplayPrepaidCards(any())).thenAnswer((_) async {});
    when(() => settingsStore.setCakePayDisplayGiftCards(any())).thenAnswer((_) async {});
  });

  CakePayCardsListViewModel createViewModel({
    required bool displayPrepaidCards,
    required bool displayGiftCards,
  }) {
    when(() => settingsStore.cakePayDisplayPrepaidCards).thenReturn(displayPrepaidCards);
    when(() => settingsStore.cakePayDisplayGiftCards).thenReturn(displayGiftCards);
    return CakePayCardsListViewModel(
      cakePayService: cakePayService,
      settingsStore: settingsStore,
    );
  }

  group("CakePayCardsListViewModel card type filters", () {
    test("starts with the persisted filter values", () {
      final viewModel = createViewModel(displayPrepaidCards: false, displayGiftCards: true);

      expect(viewModel.displayPrepaidCards, isFalse);
      expect(viewModel.displayGiftCards, isTrue);
    });

    test("starts with both filters enabled and persists the repair when both are disabled", () {
      final viewModel = createViewModel(displayPrepaidCards: false, displayGiftCards: false);

      expect(viewModel.displayPrepaidCards, isTrue);
      expect(viewModel.displayGiftCards, isTrue);
      verify(() => settingsStore.setCakePayDisplayPrepaidCards(true)).called(1);
      verify(() => settingsStore.setCakePayDisplayGiftCards(true)).called(1);
    });

    test("does not disable the last enabled filter", () {
      final viewModel = createViewModel(displayPrepaidCards: false, displayGiftCards: true);

      viewModel.toggleGiftCards();

      expect(viewModel.displayGiftCards, isTrue);
      verifyNever(() => settingsStore.setCakePayDisplayGiftCards(any()));
    });

    test("persists a toggled filter once", () {
      final viewModel = createViewModel(displayPrepaidCards: true, displayGiftCards: true);

      viewModel.togglePrepaidCards();

      expect(viewModel.displayPrepaidCards, isFalse);
      verify(() => settingsStore.setCakePayDisplayPrepaidCards(false)).called(1);
    });
  });
}
