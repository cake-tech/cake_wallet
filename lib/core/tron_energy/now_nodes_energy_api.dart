import "dart:convert";

import "package:cake_wallet/core/tron_energy/energy_order.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/utils/proxy_wrapper.dart";

class EnergyApiException extends CakeException {
  const EnergyApiException(super.message);
}

class NowNodesEnergyApi {
  static const providerName = "NOWNodes";

  static const minEnergy = 33500;
  static const maxEnergy = 1000000;

  static const _apiAuthority = "trx-energy.nownodes.io";
  static const _apiPath = "/api/v1/tron/energy";
  static const _rentDuration = "1h";
  static const _requestTimeout = Duration(seconds: 20);

  Future<Money> getPrice(int energy) async {
    final response = await ProxyWrapper()
        .get(
          clearnetUri: Uri.https(_apiAuthority, "$_apiPath/rates", {
            "resourceAmount": energy.toString(),
            "duration": _rentDuration,
          }),
        )
        .timeout(_requestTimeout);

    final body = _decode(response.statusCode, response.body);
    return Money.parse(body["amountTrx"].toString(), CryptoCurrency.trx);
  }

  Future<EnergyOrder> createOrder({required String walletAddress, required int energy}) async {
    final response = await ProxyWrapper()
        .post(
          clearnetUri: Uri.https(_apiAuthority, "$_apiPath/orders"),
          headers: {"Content-Type": "application/json"},
          body: json.encode({
            "targetWalletAddress": walletAddress,
            "resourceAmount": energy,
            "duration": _rentDuration,
          }),
        )
        .timeout(_requestTimeout);

    return EnergyOrder.fromJson(_decode(response.statusCode, response.body));
  }

  Future<EnergyOrderStatus> getOrderStatus(String orderId) async {
    final response = await ProxyWrapper()
        .get(clearnetUri: Uri.https(_apiAuthority, "$_apiPath/orders/$orderId"))
        .timeout(_requestTimeout);

    final body = _decode(response.statusCode, response.body);
    return EnergyOrderStatus.fromValue(body["status"] as String);
  }

  Map<String, dynamic> _decode(int statusCode, String body) {
    if (statusCode < 200 || statusCode >= 300) {
      throw EnergyApiException("NowNodes energy request failed with $statusCode: $body");
    }
    return json.decode(body) as Map<String, dynamic>;
  }
}
