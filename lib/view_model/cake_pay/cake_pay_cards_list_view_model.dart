import 'dart:async';

import 'package:cake_wallet/cake_pay/src/models/cake_pay_card.dart';
import 'package:cake_wallet/cake_pay/src/services/cake_pay_service.dart';
import 'package:cake_wallet/cake_pay/src/cake_pay_states.dart';
import 'package:cake_wallet/cake_pay/src/models/cake_pay_vendor.dart';
import 'package:cake_wallet/entities/country.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cake_wallet/view_model/dashboard/filter_item.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:mobx/mobx.dart';

part 'cake_pay_cards_list_view_model.g.dart';

class CakePayCardsListViewModel = CakePayCardsListViewModelBase with _$CakePayCardsListViewModel;

abstract class CakePayCardsListViewModelBase with Store {
  CakePayCardsListViewModelBase({
    required this.cakePayService,
    required SettingsStore settingsStore,
  })  : settingsStore = settingsStore,
        cakePayVendors = [],
        userCards = [],
        availableCountries = ObservableList<Country>.of(Country.allForCakePay),
        page = 1,
        displayPrepaidCards = settingsStore.cakePayDisplayPrepaidCards,
        displayGiftCards = settingsStore.cakePayDisplayGiftCards,
        displayDenominationsCards = true,
        displayCustomValueCards = true,
        scrollOffsetFromTop = 0.0,
        vendorsState = InitialCakePayVendorLoadingState(),
        createCardState = CakePayCreateCardState(),
        userCardState = UserCakePayCardsStateInitial(),
        searchString = '',
        searchMyCardsString = '' {
    // A restored/corrupted state with both filters off must not leave the
    // store empty. Persist the repair so a later toggle is not lost when
    // the view model is recreated.
    if (!displayPrepaidCards && !displayGiftCards) {
      displayPrepaidCards = true;
      displayGiftCards = true;
      unawaited(settingsStore.setCakePayDisplayPrepaidCards(true));
      unawaited(settingsStore.setCakePayDisplayGiftCards(true));
    }
    checkAuth();
    checkMaintenance();
    initialization();
  }

  static Country _getInitialCountry(FiatCurrency fiatCurrency) {
    if (fiatCurrency.countryCode == 'eur') {
      return Country.deu;
    }
    return Country.fromCode(fiatCurrency.countryCode) ?? Country.usa;
  }

  void initialization() async {
    getVendors();
    getUserCards();
  }

  final CakePayService cakePayService;
  final SettingsStore settingsStore;

  Map<String, List<FilterItem>> get createFilterItems => {
        'Card Type': [
          FilterItem(
              value: () => displayPrepaidCards,
              caption: S.current.prepaid_cards,
              onChanged: togglePrepaidCards),
          FilterItem(
              value: () => displayGiftCards,
              caption: S.current.gift_cards,
              onChanged: toggleGiftCards),
        ],
        // Uncomment if will be added to backend
        // S.current.value_type: [
        //   FilterItem(
        //       value: () => displayDenominationsCards,
        //       caption: S.current.denominations,
        //       onChanged: toggleDenominationsCards),
        //   FilterItem(
        //       value: () => displayCustomValueCards,
        //       caption: S.current.custom_value,
        //       onChanged: toggleCustomValueCards),
        // ],
      };

  String searchString;
  int page;

  late Country _initialSelectedCountry;
  late bool _initialDisplayPrepaidCards;
  late bool _initialDisplayGiftCards;
  late bool _initialDisplayDenominationsCards;
  late bool _initialDisplayCustomValueCards;

  @observable
  String? username;

  @observable
  List<CakePayCard> userCards;

  @observable
  String searchMyCardsString;

  @observable
  double scrollOffsetFromTop;

  @observable
  CakePayCreateCardState createCardState;

  @observable
  UserCakePayCardsState userCardState;

  @observable
  CakePayVendorState vendorsState;

  @observable
  bool hasMoreDataToFetch = true;

  @observable
  bool isLoadingNextPage = false;

  @observable
  List<CakePayVendor> cakePayVendors;

  @observable
  List<Country> availableCountries;

  @observable
  bool displayPrepaidCards;

  @observable
  bool displayGiftCards;

  @observable
  bool displayDenominationsCards;

  @observable
  bool displayCustomValueCards;

  @observable
  ObservableFuture<bool>? authFuture;

  @observable
  bool? isUnderMaintenance;

  @computed
  bool? get isUserAuthenticated =>
      authFuture?.status == FutureStatus.fulfilled ? authFuture?.value : null;

  @computed
  Country get selectedCountry =>
      settingsStore.selectedCakePayCountry ?? _getInitialCountry(settingsStore.fiatCurrency);

  @computed
  bool get shouldShowCountryPicker =>
      settingsStore.selectedCakePayCountry == null && availableCountries.isNotEmpty;

  @computed
  List<CakePayCard> get filteredUserCards {
    final query = searchMyCardsString.trim().toLowerCase();
    if (query.isEmpty) return userCards;
    return userCards
        .where((card) => card.name.toLowerCase().contains(query))
        .toList(growable: false);
  }

  bool get hasFiltersChanged {
    return selectedCountry != _initialSelectedCountry ||
        displayPrepaidCards != _initialDisplayPrepaidCards ||
        displayGiftCards != _initialDisplayGiftCards ||
        displayDenominationsCards != _initialDisplayDenominationsCards ||
        displayCustomValueCards != _initialDisplayCustomValueCards;
  }

  Future<void> getUserCards() async {
    //Dummy user cards // TODO: fetch from API
    userCardState = UserCakePayCardsStateFetching();
    try {
      await Future.delayed(const Duration(seconds: 2));
      final vendorsCard = cakePayVendors
          .where((vendor) => vendor.card != null)
          .map((vendor) => vendor.card!)
          .toList();
      userCards = vendorsCard.sublist(0, 10);

      vendorsCard.forEach((card) {
        if (card.name.toLowerCase().contains('amazon.com')) {
          userCards.add(card);
        }
      });

      userCardState = UserCakePayCardsStateSuccess();
      if (userCards.isEmpty) {
        userCardState = UserCakePayCardsStateNoCards();
      }
    } catch (e) {
      userCardState = UserCakePayCardsStateFailure(error: e.toString());
    }
  }

  @action
  Future<void> checkAuth() async {
    final logged = await cakePayService.isLogged();
    username = logged ? await cakePayService.getUserEmail() : null;
    authFuture = ObservableFuture.value(logged);
  }

  @action
  Future<void> checkMaintenance() async {
    try {
      isUnderMaintenance =
          await cakePayService.isUnderMaintenance().timeout(const Duration(seconds: 10));
    } catch (e) {
      printV(e);
      isUnderMaintenance = false;
    }
  }

  @action
  Future<void> getVendors({
    String? text,
    int? currentPage,
  }) async {
    vendorsState = CakePayVendorLoadingState();
    try {
      searchString = text ?? '';
      var newVendors = await cakePayService.getVendors(
          countryCode: selectedCountry.countryCode,
          page: currentPage ?? page,
          search: searchString,
          giftCards: displayGiftCards,
          prepaidCards: displayPrepaidCards);

      cakePayVendors = newVendors.where((vendor) {
        if (vendor.card == null) return false;
        if (vendor.available != true) return false;
        return true;
      }).toList();
    } catch (e) {
      printV(e);
    }
    vendorsState = CakePayVendorLoadedState();
  }

  @action
  Future<void> fetchNextPage() async {
    if (vendorsState is CakePayVendorLoadingState || !hasMoreDataToFetch || isLoadingNextPage) {
      return;
    }

    isLoadingNextPage = true;
    page++;
    try {
      var newVendors = await cakePayService.getVendors(
          countryCode: selectedCountry.countryCode,
          page: page,
          search: searchString,
          giftCards: displayGiftCards,
          prepaidCards: displayPrepaidCards);

      cakePayVendors.addAll(newVendors.where((vendor) {
        if (vendor.card == null) return false;
        if (vendor.available != true) return false;
        return true;
      }).toList());
    } catch (error) {
      if (error.toString().contains('detail":"Invalid page."')) {
        hasMoreDataToFetch = false;
      }
    } finally {
      isLoadingNextPage = false;
    }
  }

  Future<bool> isCakePayUserAuthenticated() async {
    return await cakePayService.isLogged();
  }

  void resetLoadingNextPageState() {
    hasMoreDataToFetch = true;
    page = 1;
  }

  void storeInitialFilterStates() {
    _initialSelectedCountry = selectedCountry;
    _initialDisplayPrepaidCards = displayPrepaidCards;
    _initialDisplayGiftCards = displayGiftCards;
    _initialDisplayDenominationsCards = displayDenominationsCards;
    _initialDisplayCustomValueCards = displayCustomValueCards;
  }

  @action
  void setSelectedCountry(Country country) {
    // just so it triggers the reaction even when selecting the default country
    settingsStore.selectedCakePayCountry = null;
    settingsStore.selectedCakePayCountry = country;
  }

  @action
  void setMyCardsQuery(String text) => searchMyCardsString = text;

  @action
  void togglePrepaidCards() {
    if (displayPrepaidCards && !displayGiftCards) return; // last one enabled
    displayPrepaidCards = !displayPrepaidCards;
    unawaited(settingsStore.setCakePayDisplayPrepaidCards(displayPrepaidCards));
  }

  @action
  void toggleGiftCards() {
    if (displayGiftCards && !displayPrepaidCards) return;
    displayGiftCards = !displayGiftCards;
    unawaited(settingsStore.setCakePayDisplayGiftCards(displayGiftCards));
  }

  @action
  void toggleDenominationsCards() => displayDenominationsCards = !displayDenominationsCards;

  @action
  void toggleCustomValueCards() => displayCustomValueCards = !displayCustomValueCards;

  void setScrollOffsetFromTop(double scrollOffset) {
    scrollOffsetFromTop = scrollOffset;
  }
}
