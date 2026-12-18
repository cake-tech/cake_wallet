import 'package:cake_wallet/.secrets.g.dart' as secrets;
import 'package:cake_wallet/cake_pay/src/cake_pay_exceptions.dart';
import 'package:cake_wallet/cake_pay/src/services/cake_pay_api.dart';
import "package:cake_wallet/cake_pay/src/services/cake_pay_mock_api.dart";
import "package:cake_wallet/cake_pay/src/models/cake_pay_my_orders.dart";
import 'package:cake_wallet/cake_pay/src/models/cake_pay_order.dart';
import "package:cake_wallet/cake_pay/src/models/cake_pay_user_card.dart";
import 'package:cake_wallet/cake_pay/src/models/cake_pay_vendor.dart';
import "package:cake_wallet/cake_pay/src/models/cake_pay_voucher.dart";
import 'package:cake_wallet/core/secure_storage.dart';
import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/order/order.dart";
import "package:cake_wallet/order/order_provider_description.dart";
import "package:cake_wallet/utils/feature_flag.dart";
import "package:cw_core/utils/print_verbose.dart";

class CakePayService {
  CakePayService(this.secureStorage, this._cakePayApi);

  /// `_v2` was added to log out users so they can login using the new backend
  static const cakePayEmailStorageKey = 'cake_pay_email_v2';
  static const cakePayUsernameStorageKey = 'cake_pay_username_v2';
  static const cakePayUserTokenKey = 'cake_pay_user_token_v2';

  static String get testCakePayApiKey => secrets.testCakePayApiKey;

  static String get cakePayApiKey =>
      CakePayApi.useStaging ? secrets.testCakePayApiKey : secrets.cakePayApiKey;

  static String get CSRFToken => secrets.CSRFToken;

  static String get authorization => secrets.authorization;

  final SecureStorage secureStorage;
  final CakePayApi _cakePayApi;

  CakePayApi get cakePayApi => FeatureFlag.hasDevOptions && CakePayApi.server == CakePayServer.mock
      ? CakePayMockApi(_cakePayApi)
      : _cakePayApi;

  /// Get Vendors
  Future<List<CakePayVendor>> getVendors({
    required int page,
    required String countryCode,
    String? country,
    String? search,
    List<String>? vendorIds,
    bool? giftCards,
    bool? prepaidCards,
    bool? onDemand,
    bool? custom,
  }) async {
    final result = await cakePayApi.getVendors(
        apiKey: cakePayApiKey,
        page: page,
        country: country,
        countryCode: countryCode,
        search: search,
        vendorIds: vendorIds,
        giftCards: giftCards,
        prepaidCards: prepaidCards,
        onDemand: onDemand,
        custom: custom);
    return result;
  }

  Future<bool> isUnderMaintenance() => cakePayApi.isUnderMaintenance(apiKey: cakePayApiKey);

  /// LogIn
  Future<void> logIn(String email) async {
    final userName = await cakePayApi.authenticateUser(email: email, apiKey: cakePayApiKey);
    await secureStorage.write(key: cakePayEmailStorageKey, value: userName);
    await secureStorage.write(key: cakePayUsernameStorageKey, value: userName);
  }

  /// Verify email
  Future<void> verifyEmail(String code) async {
    final email = (await secureStorage.read(key: cakePayEmailStorageKey))!;
    final credentials =
        await cakePayApi.verifyEmail(email: email, code: code, apiKey: cakePayApiKey);
    await secureStorage.write(key: cakePayUserTokenKey, value: credentials.token);
    await secureStorage.write(key: cakePayUsernameStorageKey, value: credentials.username);
  }

  Future<String?> getUserEmail() async {
    return (await secureStorage.read(key: cakePayEmailStorageKey));
  }

  /// Check is user logged
  Future<bool> isLogged() async {
    final username = await secureStorage.read(key: cakePayUsernameStorageKey) ?? '';
    final password = await secureStorage.read(key: cakePayUserTokenKey) ?? '';
    return username.isNotEmpty && password.isNotEmpty;
  }

  /// Logout
  Future<void> logout([String? email]) async {
    await secureStorage.delete(key: cakePayUsernameStorageKey);
    await secureStorage.delete(key: cakePayUserTokenKey);
    if (email != null) {
      await cakePayApi.logoutUser(email: email, apiKey: cakePayApiKey);
    }
  }

  /// Purchase Gift Card
  Future<CakePayOrder> createOrder({
    required int cardId,
    required String price,
    required int quantity,
    required bool confirmsNoVpn,
    required bool confirmsVoidedRefund,
    required bool confirmsTermsAgreed,
  }) async {
    final userEmail = (await secureStorage.read(key: cakePayEmailStorageKey))!;
    return _withUserToken(
      (token) => cakePayApi.createOrder(
        apiKey: cakePayApiKey,
        cardId: cardId,
        price: price,
        quantity: quantity,
        token: token,
        userEmail: userEmail,
        confirmsNoVpn: confirmsNoVpn,
        confirmsVoidedRefund: confirmsVoidedRefund,
        confirmsTermsAgreed: confirmsTermsAgreed,
      ),
    );
  }

  Future<CakePayOrder> findOrderById({required String orderId}) => _withUserToken(
        (token) => cakePayApi.getOrderById(
          orderId: orderId,
          token: token,
        ),
      );

  /// Gift cards bought by the user, one entry per purchased unit, newest first.
  Future<List<CakePayUserCard>> getUserCards() => _withUserToken((token) async {
        final orders = <CakePayMyOrder>[];
        var page = 1;
        var hasNextPage = true;

        while (hasNextPage) {
          final result = await cakePayApi.getMyOrders(token: token, page: page);
          orders.addAll(result.orders);
          hasNextPage = result.hasNextPage;
          page++;
        }

        return CakePayUserCard.fromOrders(orders);
      });

  /// Only the newest page of purchased cards.
  Future<List<CakePayUserCard>> getLatestUserCards() => _withUserToken((token) async {
        final result = await cakePayApi.getMyOrders(token: token, page: 1);
        return CakePayUserCard.fromOrders(result.orders);
      });

  /// Only an order that already has its codes is listed in My Cards.
  Future<bool> isOrderInMyCards({required String orderId}) async {
    if (!await isLogged()) {
      return false;
    }

    try {
      return await _withUserToken((token) async {
        var page = 1;
        var hasNextPage = true;

        // Orders come newest first, so stop paging once the order shows up.
        while (hasNextPage) {
          final result = await cakePayApi.getMyOrders(token: token, page: page);

          // An order with no codes yet still ends the search, even though My Cards skips it.
          for (final order in result.orders) {
            if (order.orderId == orderId) {
              return CakePayUserCard.fromOrders([order]).isNotEmpty;
            }
          }

          hasNextPage = result.hasNextPage;
          page++;
        }

        return false;
      });
    } catch (e) {
      printV(e);
      return false;
    }
  }

  /// A finished Cake Pay order opens in My Cards only when its card is listed there.
  Future<bool> canOpenOrderInMyCards(Order order) async {
    if (!FeatureFlag.isCakePayRedemptionFlowEnabled) {
      return false;
    }

    if (order.orderProvider != OrderProviderDescription.cakePay) {
      return false;
    }

    if (order.state != TradeState.complete && order.state != TradeState.confirmed) {
      return false;
    }

    return isOrderInMyCards(orderId: order.id).timeout(
      const Duration(seconds: 15),
      onTimeout: () => false,
    );
  }

  /// Run the VPN/location checks and reveal the codes of a purchased order.
  Future<CakePayRedemption> redeem({required String redemptionToken}) => _withUserToken(
        (token) => cakePayApi.getRedemption(redemptionToken: redemptionToken, token: token),
      );

  ///Simulate Purchase Gift Card
  Future<String> simulatePayment({required String orderId}) => _withUserToken(
        (token) => cakePayApi.simulatePayment(
          CSRFToken: CSRFToken,
          authorization: authorization,
          token: token,
          orderId: orderId,
        ),
      );

  /// Wrapper for requests with user token
  Future<T> _withUserToken<T>(Future<T> Function(String token) request) async {
    try {
      final token = await secureStorage.read(key: cakePayUserTokenKey) ?? '';

      if (token.isEmpty) {
        throw const CakePayUnauthorizedException();
      }

      return await request(token);
    } on CakePayUnauthorizedException {
      await logout();
      rethrow;
    }
  }
}
