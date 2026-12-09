import "dart:io";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/core/secure_storage.dart";
import "package:cake_wallet/src/screens/support_chat/widgets/chatwoot_widget.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:http/http.dart"; // very_insecure_http_do_not_use

const chatwootBaseUrl = "https://app.chatwoot.com";

Uri chatwootWidgetUrl({String locale = "en", String authToken = ""}) =>
    Uri.parse("$chatwootBaseUrl/widget").replace(queryParameters: {
      "website_token": secrets.chatwootWebsiteToken,
      "locale": locale,
      if (authToken.isNotEmpty) "cw_conversation": authToken,
    });

class ChatwootApi {
  ChatwootApi(this._secureStorage);

  final SecureStorage _secureStorage;

  Uri _uri(String path) => Uri.parse(
    "$chatwootBaseUrl/api/v1/widget/$path",
  ).replace(queryParameters: {"website_token": secrets.chatwootWebsiteToken, "locale": "en"});

  Future<String> _authToken() async {
    final stored = (await _secureStorage.read(key: COOKIE_KEY)) ?? "";
    final response = await ProxyWrapper().get(clearnetUri: chatwootWidgetUrl(authToken: stored));
    if (response.statusCode != 200) {
      throw HttpException("Chatwoot widget failed: ${response.statusCode}");
    }

    final token = RegExp(r"window\.authToken = '([^']+)'").firstMatch(response.body)?.group(1);
    if (token == null) {
      throw const HttpException("Chatwoot widget page has no auth token");
    }
    if (token != stored) {
      await _secureStorage.write(key: COOKIE_KEY, value: token);
    }
    return token;
  }

  Future<void> sendAttachment(File file, {required String fileName}) async {
    final request = MultipartRequest("POST", _uri("messages"))
      ..headers["X-Auth-Token"] = await _authToken()
      ..fields["message[timestamp]"] = DateTime.now().toString()
      ..fields["message[referer_url]"] = ""
      ..files.add(
        await MultipartFile.fromPath("message[attachments][]", file.path, filename: fileName),
      );

    final client = ProxyWrapper().getHttpIOClient();
    try {
      final response = await Response.fromStream(await client.send(request));
      if (response.statusCode != 200) {
        throw HttpException("Chatwoot upload failed: ${response.statusCode} ${response.body}");
      }
    } finally {
      client.close();
    }
  }
}
