import 'dart:async';

import "package:cake_wallet/cake_pay/src/cake_pay_exceptions.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_user_card.dart";
import "package:cake_wallet/cake_pay/src/services/cake_pay_api.dart";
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
import "package:shared_preferences/shared_preferences.dart";

part 'cake_pay_cards_list_view_model.g.dart';

class CakePayCardsListViewModel = CakePayCardsListViewModelBase with _$CakePayCardsListViewModel;

abstract class CakePayCardsListViewModelBase with Store {
  CakePayCardsListViewModelBase({
    required this.cakePayService,
    required this.settingsStore,
    required this.sharedPreferences,
  }) : cakePayVendors = [],
       _openedCards = ObservableSet.of(
         sharedPreferences.getStringList(_openedCardsKey) ?? const <String>[],
       ),
       userCards = [],
       availableCountries = ObservableList<Country>.of(Country.allForCakePay),
       page = 1,
       displayPrepaidCards = true,
       displayGiftCards = true,
       displayDenominationsCards = true,
       displayCustomValueCards = true,
       scrollOffsetFromTop = 0.0,
       vendorsState = InitialCakePayVendorLoadingState(),
       createCardState = CakePayCreateCardState(),
       userCardState = UserCakePayCardsStateInitial(),
       searchString = '',
       searchMyCardsString = '' {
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
  }

  final CakePayService cakePayService;
  final SettingsStore settingsStore;
  final SharedPreferences sharedPreferences;

  static const _openedCardsKey = "cake_pay_opened_cards";

  /// Keys of the cards whose details were revealed at least once.
  final ObservableSet<String> _openedCards;

  bool isNewCard(CakePayUserCard card) => !_openedCards.contains(card.uniqueKey);

  /// Called once the codes are on screen, so a sheet dismissed mid-redeem keeps the badge.
  Future<void> markCardOpened(CakePayUserCard card) async {
    if (!_openedCards.add(card.uniqueKey)) {
      return;
    }

    try {
      await sharedPreferences.setStringList(_openedCardsKey, _openedCards.toList());
    } catch (e) {
      printV(e);
    }
  }

  Map<String, List<FilterItem>> get createFilterItems => {
    'Card Type': [
      FilterItem(
        value: () => displayPrepaidCards,
        caption: S.current.prepaid_cards,
        onChanged: togglePrepaidCards,
      ),
      FilterItem(
        value: () => displayGiftCards,
        caption: S.current.gift_cards,
        onChanged: toggleGiftCards,
      ),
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
  List<CakePayUserCard> userCards;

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
  List<CakePayUserCard> get filteredUserCards {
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

  Future<(CakePayServer, bool, String?)> _cardsSession() async =>
      (CakePayApi.server, await cakePayService.isLogged(), await cakePayService.getUserEmail());

  int _userCardsRequests = 0;
  int _appliedUserCardsRequest = 0;

  @action
  Future<void> getUserCards({bool showLoading = true}) async {
    final request = ++_userCardsRequests;
    final appliedAtStart = _appliedUserCardsRequest;
    final session = await _cardsSession();
    final (_, isLogged, _) = session;

    if (!isLogged) {
      userCards = [];
      userCardState = UserCakePayCardsStateInitial();
      return;
    }

    if (showLoading) {
      userCardState = UserCakePayCardsStateFetching();
    }

    try {
      final fetchedCards = await cakePayService.getUserCards();

      if (await _cardsSession() != session || request < _appliedUserCardsRequest) {
        return;
      }

      _appliedUserCardsRequest = request;
      userCards = fetchedCards;
      userCardState = userCards.isEmpty
          ? UserCakePayCardsStateNoCards()
          : UserCakePayCardsStateSuccess();
    } on CakePayUnauthorizedException catch (e) {
      // The service already dropped the stored session.
      printV(e);

      await checkAuth();
    } catch (e) {
      printV(e);

      // A load that succeeded meanwhile has fresher cards than this error.
      if (await _cardsSession() != session || _appliedUserCardsRequest != appliedAtStart) {
        return;
      }

      // given this function also runs in the background, only fail if on initial load
      // otherwise a page full of cards gets wiped due to a temporary error
      if (showLoading || userCards.isEmpty) {
        userCardState = UserCakePayCardsStateFailure(error: S.current.cakepay_cards_load_failed);
      }
    }
  }

  static const _userCardsPollInterval = Duration(seconds: 5);
  static const _maxUserCardsRetryDelay = Duration(minutes: 1);

  Timer? _userCardsTimer;
  Future<void>? _userCardsRefresh;
  bool _isFullUserCardsRefresh = false;
  Duration _userCardsRetryDelay = _userCardsPollInterval;
  DateTime? _nextUserCardsRetry;

  /// Refreshes the user's cards in the background every [_userCardsPollInterval], so purchases
  /// made elsewhere (another device, the web) show up. Call it only while the cards are visible.
  void startUserCardsPolling() {
    _userCardsTimer?.cancel();
    _userCardsTimer = Timer.periodic(_userCardsPollInterval, (_) => _pollUserCards());
  }

  void stopUserCardsPolling() {
    _userCardsTimer?.cancel();
    _userCardsTimer = null;
  }

  /// Silently re-fetches every page of the user's cards, joining a full refresh already running.
  Future<void> refreshUserCards() async {
    // The poll's new-orders check doesn't reload the cards on screen, so wait for it and reload.
    while (_userCardsRefresh != null && !_isFullUserCardsRefresh) {
      await _userCardsRefresh;
    }

    return _userCardsRefresh ??
        _runUserCardsRefresh(() => getUserCards(showLoading: false), isFull: true);
  }

  Future<void> _runUserCardsRefresh(Future<void> Function() refresh, {required bool isFull}) {
    late final Future<void> running;
    running = refresh().whenComplete(() {
      if (identical(_userCardsRefresh, running)) {
        _userCardsRefresh = null;
      }
    });

    _isFullUserCardsRefresh = isFull;
    return _userCardsRefresh = running;
  }

  Future<void> _pollUserCards() async {
    if (_userCardsRefresh != null) {
      return;
    }

    final isLoaded =
        userCardState is UserCakePayCardsStateSuccess ||
        userCardState is UserCakePayCardsStateNoCards;

    if (isLoaded) {
      return _runUserCardsRefresh(_fetchUserCardsIfNewOrders, isFull: false);
    }

    final nextRetry = _nextUserCardsRetry;
    if (nextRetry != null && DateTime.now().isBefore(nextRetry)) {
      return;
    }

    await refreshUserCards();

    if (userCardState is UserCakePayCardsStateFailure) {
      _nextUserCardsRetry = DateTime.now().add(_userCardsRetryDelay);
      _userCardsRetryDelay = _userCardsRetryDelay * 2 > _maxUserCardsRetryDelay
          ? _maxUserCardsRetryDelay
          : _userCardsRetryDelay * 2;
    } else {
      _nextUserCardsRetry = null;
      _userCardsRetryDelay = _userCardsPollInterval;
    }
  }

  Future<void> _fetchUserCardsIfNewOrders() async {
    try {
      final knownOrderIds = userCards.map((card) => card.orderId).toSet();

      final latestUserCards = await cakePayService.getLatestUserCards();
      final hasNewCards = latestUserCards.any((card) => !knownOrderIds.contains(card.orderId));

      // There is a purchase we don't have yet, call the full fetch (every page)
      if (hasNewCards) {
        await getUserCards(showLoading: false);
      }
    } on CakePayUnauthorizedException catch (e) {
      printV(e);
      await checkAuth();
    } catch (e) {
      printV(e);
    }
  }

  /// Runs the VPN/location checks and reveals the codes of [card].
  Future<CakePayRedemptionState> redeem(CakePayUserCard card) async {
    try {
      final redemption = await cakePayService.redeem(redemptionToken: card.redemptionToken);

      if (!redemption.allowed) {
        return CakePayRedemptionStateBlocked(
          message: redemption.message ?? S.current.cakepay_redemption_unavailable,
          reason: redemption.blockReason,
        );
      }

      final voucher = card.voucherFrom(redemption.vouchers);
      if (voucher == null) {
        return CakePayRedemptionStateBlocked(message: S.current.cakepay_no_gift_code_returned);
      }

      return CakePayRedemptionStateSuccess(voucher: voucher);
    } on CakePayUnauthorizedException catch (e) {
      printV(e);

      await checkAuth();

      return CakePayRedemptionStateFailure(error: e.toString());
    } on CakePayRedemptionLinkInvalidException catch (e) {
      printV(e);

      return CakePayRedemptionStateFailure(error: e.toString());
    } catch (e) {
      printV(e);

      return CakePayRedemptionStateFailure(error: S.current.cakepay_redemption_unavailable);
    }
  }

  @action
  Future<void> checkAuth() async {
    final logged = await cakePayService.isLogged();
    username = logged ? await cakePayService.getUserEmail() : null;
    authFuture = ObservableFuture.value(logged);

    // Always a fresh load: a running one may belong to the previous session, or be the refresh
    // that called this after its token expired.
    await _runUserCardsRefresh(getUserCards, isFull: true);
  }

  Future<void> setServer(CakePayServer server) async {
    if (!CakePayApi.canSelectServer || server == CakePayApi.server) {
      return;
    }

    await CakePayApi.saveServerChoice(sharedPreferences, server);
    await cakePayService.logout();

    resetLoadingNextPageState();
    await Future.wait([checkAuth(), getVendors(), checkMaintenance()]);
  }

  @action
  Future<void> checkMaintenance() async {
    final server = CakePayApi.server;
    bool underMaintenance;

    try {
      underMaintenance = await cakePayService.isUnderMaintenance().timeout(
        const Duration(seconds: 10),
      );
    } catch (e) {
      printV(e);
      underMaintenance = false;
    }

    if (server == CakePayApi.server) {
      isUnderMaintenance = underMaintenance;
    }
  }

  @action
  Future<void> getVendors({String? text, int? currentPage}) async {
    vendorsState = CakePayVendorLoadingState();
    try {
      searchString = text ?? '';
      var newVendors = await cakePayService.getVendors(
        countryCode: selectedCountry.countryCode,
        page: currentPage ?? page,
        search: searchString,
        giftCards: displayGiftCards,
        prepaidCards: displayPrepaidCards,
      );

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
        prepaidCards: displayPrepaidCards,
      );

      cakePayVendors.addAll(
        newVendors.where((vendor) {
          if (vendor.card == null) return false;
          if (vendor.available != true) return false;
          return true;
        }).toList(),
      );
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
  void togglePrepaidCards() => displayPrepaidCards = !displayPrepaidCards;

  @action
  void toggleGiftCards() => displayGiftCards = !displayGiftCards;

  @action
  void toggleDenominationsCards() => displayDenominationsCards = !displayDenominationsCards;

  @action
  void toggleCustomValueCards() => displayCustomValueCards = !displayCustomValueCards;

  void setScrollOffsetFromTop(double scrollOffset) {
    scrollOffsetFromTop = scrollOffset;
  }
}
