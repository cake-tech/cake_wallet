import 'dart:convert';

import "package:cake_wallet/buy/buy_sell_exceptions.dart";
import 'package:cake_wallet/cake_pay/src/cake_pay_exceptions.dart';
import "package:cake_wallet/cake_pay/src/models/cake_pay_my_orders.dart";
import 'package:cake_wallet/cake_pay/src/models/cake_pay_order.dart';
import "package:cake_wallet/cake_pay/src/models/cake_pay_voucher.dart";
import 'package:cake_wallet/cake_pay/src/models/cake_pay_user_credentials.dart';
import 'package:cake_wallet/cake_pay/src/models/cake_pay_vendor.dart';
import 'package:cake_wallet/utils/feature_flag.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:cw_core/utils/print_verbose.dart';
import "package:shared_preferences/shared_preferences.dart";

enum CakePayServer { production, staging, mock }

class CakePayApi {
  CakePayApi(SharedPreferences sharedPreferences) {
    loadServerChoice(sharedPreferences);
  }

  /// Only non-production builds can pick the server; production always uses the prod one.
  static const canSelectServer = FeatureFlag.hasDevOptions;

  static const serverPreferencesKey = "cake_pay_server";

  static CakePayServer server = canSelectServer ? CakePayServer.staging : CakePayServer.production;

  static bool get useStaging => server == CakePayServer.staging;

  static bool get isATestServer => server != CakePayServer.production;

  static void loadServerChoice(SharedPreferences preferences) {
    if (!canSelectServer) {
      return;
    }

    final saved = preferences.getString(serverPreferencesKey);
    server = CakePayServer.values.firstWhere(
      (choice) => choice.name == saved,
      orElse: () => CakePayServer.staging,
    );
  }

  static Future<void> saveServerChoice(SharedPreferences preferences, CakePayServer choice) async {
    if (!canSelectServer) {
      return;
    }

    server = choice;
    await preferences.setString(serverPreferencesKey, choice.name);
  }

  static const baseTestCakePayUri = 'api-stg.cakepay.com';
  static const baseProdCakePayUri = 'api-prod.cakepay.com';

  static String get baseCakePayUri => useStaging ? baseTestCakePayUri : baseProdCakePayUri;

  static const vendorsPath = '/api/marketplace/vendors';
  static const authPath = '/api/accounts/auth';
  static final verifyEmailPath = '/api/accounts/auth/verify';
  static final logoutPath = '/api/accounts/logout';
  static final orderPath = '/api/orders/order';
  static final simulatePaymentPath = '/api/orders/simulate-payment';
  static final myOrdersPath = "/api/orders/my_orders/";
  static final redemptionPath = "/api/orders/redemption";
  static const statusPath = "/api/core/status";

  /// AuthenticateUser
  Future<String> authenticateUser({required String email, required String apiKey}) async {
    try {
      final uri = Uri.https(baseCakePayUri, authPath);
      final headers = {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Authorization': 'Api-Key $apiKey',
      };
      final response = await ProxyWrapper().post(
        clearnetUri: uri,
        headers: headers,
        body: json.encode({'email': email}),
      );

      if (response.statusCode != 200) {
        throw BuySellProviderResponseException('Unexpected http status: ${response.statusCode}');
      }

      final bodyJson = json.decode(response.body) as Map<String, dynamic>;

      if (bodyJson.containsKey('user') && bodyJson['user']['email'] != null) {
        return bodyJson['user']['email'] as String;
      }

      throw BuySellProviderResponseException('Failed to authenticate user with error: $bodyJson');
    } catch (e) {
      throw BuySellProviderResponseException('Failed to authenticate user with error: $e');
    }
  }

  /// Verify email
  Future<CakePayUserCredentials> verifyEmail({
    required String email,
    required String code,
    required String apiKey,
  }) async {
    final uri = Uri.https(baseCakePayUri, verifyEmailPath);
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Api-Key $apiKey',
    };
    final query = <String, String>{'email': email, 'otp': code};

    final response = await ProxyWrapper().post(
      clearnetUri: uri,
      headers: headers,
      body: json.encode(query),
    );

    if (response.statusCode != 200) {
      throw CakePayResponseException('Unexpected http status: ${response.statusCode}');
    }

    final bodyJson = json.decode(response.body) as Map<String, dynamic>;

    if (bodyJson.containsKey('error')) {
      throw CakePayResponseException(bodyJson['error'] as String);
    }

    if (bodyJson.containsKey('token')) {
      final token = bodyJson['token'] as String;
      final userEmail = bodyJson['user']['email'] as String;
      return CakePayUserCredentials(userEmail, token);
    } else {
      throw CakePayResponseException('E-mail verification failed.');
    }
  }

  /// createOrder
  Future<CakePayOrder> createOrder({
    required String apiKey,
    required int cardId,
    required String price,
    required int quantity,
    required String userEmail,
    required String token,
    required bool confirmsNoVpn,
    required bool confirmsVoidedRefund,
    required bool confirmsTermsAgreed,
  }) async {
    final uri = Uri.https(baseCakePayUri, orderPath);

    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Token $token',
    };

    final body = json.encode({
      'card_id': cardId,
      'price': price,
      'quantity': quantity,
      'user_email': userEmail,
      'send_email': true,
      'confirms_no_vpn': confirmsNoVpn,
      'confirms_voided_refund': confirmsVoidedRefund,
      'confirms_terms_agreed': confirmsTermsAgreed,
    });

    final response = await ProxyWrapper().post(
      clearnetUri: uri,
      headers: headers,
      body: body,
    );

    if (response.statusCode == 401) {
      throw const CakePayUnauthorizedException();
    }

    if (response.statusCode == 201) {
      final data = json.decode(response.body) as Map<String, dynamic>;
      return CakePayOrder.fromMap(data);
    }

    String message = 'Server error ${response.statusCode}';

    final isJson = response.headers['content-type']?.contains('application/json') == true ||
        response.body.trim().startsWith(RegExp(r'[\{\[]'));

    if (isJson) {
      try {
        final decoded = json.decode(response.body);
        if (decoded is List && decoded.isNotEmpty) {
          message = decoded.first.toString();
        } else if (decoded is Map && decoded['detail'] != null) {
          message = decoded['detail'].toString();
        } else {
          message = decoded.toString();
        }
      } on FormatException {}
    }

    throw CakePayResponseException(message);
  }

  /// Get Order by ID
  Future<CakePayOrder> getOrderById({required String orderId, required String token}) async {
    final uri = Uri.https(baseCakePayUri, '$orderPath/$orderId');
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Token $token',
    };
    final response = await ProxyWrapper().get(
      clearnetUri: uri,
      headers: headers,
    );

    if (response.statusCode == 401) {
      throw const CakePayUnauthorizedException();
    }

    if (response.statusCode != 200) {
      throw CakePayResponseException('Unexpected http status: ${response.statusCode}');
    }

    final bodyJson = json.decode(response.body) as Map<String, dynamic>;

    return CakePayOrder.fromMap(bodyJson);
  }

  /// Get one page of the user's orders (20 per page, newest first).
  Future<CakePayMyOrdersPage> getMyOrders({
    required String token,
    required int page,
  }) async {
    final uri = Uri.https(baseCakePayUri, myOrdersPath, {"page": page.toString()});
    final headers = {
      "Accept": "application/json",
      "Content-Type": "application/json",
      "Authorization": "Token $token",
    };
    final response = await ProxyWrapper().get(clearnetUri: uri, headers: headers);

    if (response.statusCode == 401) {
      throw const CakePayUnauthorizedException();
    }

    if (response.statusCode != 200) {
      throw CakePayApiException("Unexpected http status: ${response.statusCode}");
    }

    return CakePayMyOrdersPage.fromJson(json.decode(response.body) as Map<String, dynamic>);
  }

  /// Run the security checks and, unless [checkOnly], reveal the codes of an order.
  ///
  /// A blocked redemption (403) is returned as a [CakePayRedemption] with `allowed == false`
  /// rather than thrown, so the server's message can be shown as is.
  Future<CakePayRedemption> getRedemption({
    required String redemptionToken,
    required String token,
    bool checkOnly = false,
  }) async {
    final uri = Uri.https(
      baseCakePayUri,
      "$redemptionPath/$redemptionToken/",
      checkOnly ? {"check_only": "true"} : null,
    );
    final headers = {
      "Accept": "application/json",
      "Content-Type": "application/json",
      "Authorization": "Token $token",
    };
    final response = await ProxyWrapper().get(clearnetUri: uri, headers: headers);

    if (response.statusCode == 401) {
      throw const CakePayUnauthorizedException();
    }

    if (response.statusCode == 404) {
      throw const CakePayRedemptionLinkInvalidException();
    }

    if (response.statusCode != 200 && response.statusCode != 403) {
      throw CakePayApiException("Unexpected http status: ${response.statusCode}");
    }

    return CakePayRedemption.fromJson(json.decode(response.body) as Map<String, dynamic>);
  }

  ///Simulate Payment
  Future<String> simulatePayment(
      {required String CSRFToken,
      required String authorization,
      required String orderId,
      required String token}) async {
    final uri = Uri.https(baseCakePayUri, simulatePaymentPath);

    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Token $token',
    };

    final body = json.encode({
      'order_id': orderId,
    });

    final response = await ProxyWrapper().post(
      clearnetUri: uri,
      headers: headers,
      body: body,
    );

    printV('Response: ${response.statusCode}');

    if (response.statusCode == 401) {
      throw const CakePayUnauthorizedException();
    }

    if (response.statusCode != 200) {
      throw CakePayResponseException('Unexpected http status: ${response.statusCode}');
    }

    final bodyJson = json.decode(response.body) as Map<String, dynamic>;

    return 'You just SIMULATED a buying of a gift card with ID: ${bodyJson['order_id']}';
  }

  /// Logout
  Future<void> logoutUser({required String email, required String apiKey}) async {
    final uri = Uri.https(baseCakePayUri, logoutPath);
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Api-Key $apiKey',
    };

    try {
      final response = await ProxyWrapper().post(
        clearnetUri: uri,
        headers: headers,
        body: json.encode({'email': email}),
      );

      if (response.statusCode != 200) {
        throw CakePayResponseException('Unexpected http status: ${response.statusCode}');
      }
    } catch (e) {
      printV('Caught exception: $e');
    }
  }

  /// Get Vendors
  Future<List<CakePayVendor>> getVendors({
    required String apiKey,
    required int page,
    required String countryCode,
    String? country,
    String? search,
    List<String>? vendorIds,
    bool? giftCards = true,
    bool? prepaidCards = true,
    bool? onDemand,
    bool? custom,
  }) async {
    var queryParams = {
      'page': page.toString(),
      'country_code': countryCode,
      if (search != null && search.isNotEmpty) 'search': search,
      if (vendorIds != null && vendorIds.isNotEmpty) 'vendor_ids': vendorIds.join(','),
    };

    if (giftCards == false || prepaidCards == false) {
      queryParams['gift_cards'] = giftCards.toString();
      queryParams['prepaid_cards'] = prepaidCards.toString();
    }

    final uri = Uri.https(baseCakePayUri, vendorsPath, queryParams);

    var headers = {
      'accept': 'application/json; charset=UTF-8',
      'Content-Type': 'application/json; charset=UTF-8',
      'Authorization': 'Api-Key $apiKey',
    };

    var response = await ProxyWrapper().get(clearnetUri: uri, headers: headers);

    if (response.statusCode != 200) {
      throw CakePayResponseException(
          'Failed to fetch vendors: statusCode - ${response.statusCode}, queryParams -$queryParams, response - ${response.body}');
    }

    final bodyJson = json.decode(response.body);

    if (bodyJson is List<dynamic> && bodyJson.isEmpty) {
      return [];
    }

    return (bodyJson['results'] as List)
        .map((e) => CakePayVendor.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<bool> isUnderMaintenance({required String apiKey}) async {
    final uri = Uri.https(baseCakePayUri, statusPath);
    final headers = {"Accept": "application/json", "Authorization": "Api-Key $apiKey"};

    final response = await ProxyWrapper().get(clearnetUri: uri, headers: headers);

    if (response.statusCode != 200) {
      throw CakePayResponseException(
        "Failed to fetch status: statusCode - ${response.statusCode}, response - ${response.body}",
      );
    }

    final bodyJson = json.decode(response.body) as Map<String, dynamic>;
    return bodyJson["maintenance"] == true;
  }
}
