import "dart:convert";

import "package:cw_core/utils/proxy_wrapper.dart";
import "package:json_annotation/json_annotation.dart";

enum HttpMethod { get, post }

abstract class ApiRequest<Res> {
  const ApiRequest() : method = HttpMethod.get, queryParameters = null;

  const ApiRequest.post({this.queryParameters}) : method = HttpMethod.post;

  @JsonKey(includeToJson: false, includeFromJson: false)
  final HttpMethod method;

  @JsonKey(includeToJson: false, includeFromJson: false)
  final Map<String, dynamic>? queryParameters;

  // no it can't be String get path because the json serializer would break lol
  String path();

  Map<String, dynamic> toJson();

  Res decode(Object json);
}

class ProviderHttpException implements Exception {
  ProviderHttpException(
    this.statusCode,
    this.message, {
    required this.body,
    this.json,
    this.headers = const {},
  });

  final int statusCode;
  final String message;
  final String body;

  final Object? json;

  final Map<String, String> headers;

  @override
  String toString() => message;
}

class ProviderApi {
  ProviderApi(this._proxy, {required this.authority, this.scheme = "https", this.onionAuthority, this.useTorOnly = false, this.headers = const {}, this.errorMessage});

  final ProxyWrapper _proxy;
  final String authority;
  final String scheme;
  final String? onionAuthority;
  final bool useTorOnly;
  final Map<String, String> headers;


  Uri _clearUri(String path, Map<String, dynamic>? queryParams) => scheme == "http"
      ? Uri.http(authority, path, queryParams)
      : Uri.https(authority, path, queryParams);

  Future<Uri> _getUri(String path, Map<String, dynamic>? queryParams) async {
    if(onionAuthority == null || !CakeTor.instance!.started) return _clearUri(path, queryParams);


    final uri = Uri.http(onionAuthority!, path, queryParams);

    if (useTorOnly) {
      return uri;
    }

    try {
      await ProxyWrapper().get(clearnetUri: uri);
      return uri;
    } catch (e) {
      return _clearUri(path, queryParams);
    }
  }


  // every provider has a slightly different way of providing the error message
  // we pass in a function for this to show a meaningful error in logs instead of Instance of WhateverException
  final String? Function(Map<String, dynamic> json)? errorMessage;

  Future<Res> send<Res>(
    ApiRequest<Res> request, {
    Map<String, String> headers = const {},
    Exception? Function(ProviderHttpException error)? mapError,
  }) async {
    final queryParams =
        request.queryParameters ?? (request.method == HttpMethod.get ? request.toJson() : null);
    final response = switch (request.method) {
      HttpMethod.get => await _proxy.get(
        clearnetUri: await _getUri(request.path(), queryParams),
        headers: {...this.headers, ...headers},
      ),
      HttpMethod.post => await _proxy.post(
        clearnetUri: await _getUri(request.path(), queryParams),
        headers: {...this.headers, ...headers, "Content-Type": "application/json"},
        body: json.encode(request.toJson()),
      ),
    };

    if (response.statusCode < 200 || response.statusCode > 299) {
      final error = _error(response.statusCode, response.body, response.headers);
      throw mapError?.call(error) ?? error;
    }

    return request.decode(json.decode(response.body) as Object);
  }

  ProviderHttpException _error(int statusCode, String body, Map<String, String> headers) {
    final decoded = _tryDecode(body);
    final parsed = decoded is Map<String, dynamic> ? errorMessage?.call(decoded) : null;
    final message = parsed ?? (decoded == null ? "HTTP $statusCode" : "HTTP $statusCode: $body");
    return ProviderHttpException(statusCode, message, body: body, json: decoded, headers: headers);
  }

  static Object? _tryDecode(String body) {
    try {
      return json.decode(body);
    } on FormatException {
      return null;
    }
  }
}
