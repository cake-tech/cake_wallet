import 'dart:convert';

import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:on_chain/tron/tron.dart';
import '.secrets.g.dart' as secrets;

class TronHTTPProvider implements TronServiceProvider {
  TronHTTPProvider({required this.url, this.defaultRequestTimeout = const Duration(seconds: 30)});

  @override
  final String url;
  late final client = ProxyWrapper().getHttpIOClient();
  final Duration defaultRequestTimeout;

  @override
  Future<Map<String, dynamic>> get(TronRequestDetails params, [Duration? timeout]) async {
    final response = await client.get(Uri.parse(params.url(url)), headers: {
      'Content-Type': 'application/json',
      if (url.contains("trongrid")) 'TRON-PRO-API-KEY': secrets.tronGridApiKey,
      if (url.contains("nownodes")) 'api-key': secrets.tronNowNodesApiKey,
    }).timeout(timeout ?? defaultRequestTimeout);
    return _decode(response.statusCode, response.body);
  }

  @override
  Future<Map<String, dynamic>> post(TronRequestDetails params, [Duration? timeout]) async {
    final response = await client
        .post(Uri.parse(params.url(url)),
            headers: {
              'Content-Type': 'application/json',
              if (url.contains("trongrid")) 'TRON-PRO-API-KEY': secrets.tronGridApiKey,
              if (url.contains("nownodes")) 'api-key': secrets.tronNowNodesApiKey,
            },
            body: params.toRequestBody())
        .timeout(timeout ?? defaultRequestTimeout);
    return _decode(response.statusCode, response.body);
  }

  Map<String, dynamic> _decode(int statusCode, String body) {
    if (statusCode < 200 || statusCode >= 300) {
      throw ServerResponseException("Tron node request failed with $statusCode");
    }
    return json.decode(body) as Map<String, dynamic>;
  }
}
