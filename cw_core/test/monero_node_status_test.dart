import "dart:convert";
import "dart:io";

import "package:crypto/crypto.dart";
import "package:cw_core/node.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

// Self-signed for localhost and only used here, like the certificate monerod creates by default.
const _certificate = """
-----BEGIN CERTIFICATE-----
MIIBfzCCASWgAwIBAgIUKleuneQgVZg3ER4sID6QpsDlrZcwCgYIKoZIzj0EAwIw
FDESMBAGA1UEAwwJbG9jYWxob3N0MCAXDTI2MTIyNDEwMTkzOFoYDzIxMjYxMTMw
MTAxOTM4WjAUMRIwEAYDVQQDDAlsb2NhbGhvc3QwWTATBgcqhkjOPQIBBggqhkjO
PQMBBwNCAASqG/18OEujBmTLo92D+JEh93fNdN4vwVcknPPHzdb1QPt6NfmS3daL
UfrNLPyH6uGxF/N+UvlE6tkBJIDV5vqlo1MwUTAdBgNVHQ4EFgQUA6VSDAZTxYud
mOmIIOANvkOPxSMwHwYDVR0jBBgwFoAUA6VSDAZTxYudmOmIIOANvkOPxSMwDwYD
VR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAgNIADBFAiAU10aNFgP82E38uqt8Tuj7
wFW1st3vsjv/wuJmvgYaXAIhAL0q3eWxiNE/UEZu0NClTm16951KzujgDd2CbQ5/
Y2Tn
-----END CERTIFICATE-----
""";
const _privateKey = """
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgXMh5cf4pybDQU/vC
HmTULtc8p+kdR0Ma16v7Mg5lpvShRANCAASqG/18OEujBmTLo92D+JEh93fNdN4v
wVcknPPHzdb1QPt6NfmS3daLUfrNLPyH6uGxF/N+UvlE6tkBJIDV5vql
-----END PRIVATE KEY-----
""";

const _login = "user";
const _password = "pass";

String _md5(String input) => md5.convert(utf8.encode(input)).toString();

/// Answers `get_info` like monerod. With [requireLogin] it wants an HTTP digest login, and like
/// monerod it only accepts a nonce on the connection it was handed out on.
Future<Node> _startNode({
  required bool selfSignedSSL,
  required bool requireLogin,
  String password = _password,
}) async {
  final server = selfSignedSSL
      ? await HttpServer.bindSecure(
          InternetAddress.loopbackIPv4,
          0,
          SecurityContext()
            ..useCertificateChainBytes(utf8.encode(_certificate))
            ..usePrivateKeyBytes(utf8.encode(_privateKey)),
        )
      : await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));

  server.listen((request) async {
    await request.drain<void>();
    final response = request.response;
    final nonce = base64.encode(utf8.encode("nonce-${request.connectionInfo!.remotePort}"));

    if (requireLogin && !_isLoggedIn(request, nonce)) {
      response.statusCode = HttpStatus.unauthorized;
      response.headers.noFolding(HttpHeaders.wwwAuthenticateHeader);
      for (final algorithm in ["MD5-sess", "MD5"]) {
        response.headers.add(
          HttpHeaders.wwwAuthenticateHeader,
          'Digest qop="auth",algorithm=$algorithm,realm="monero-rpc",nonce="$nonce",stale=false',
        );
      }
    } else {
      response.write('{"id": "0", "jsonrpc": "2.0", "result": {"offline": false}}');
    }
    await response.close();
  });

  return Node(
    uri: "localhost:${server.port}",
    type: WalletType.monero,
    useSSL: selfSignedSSL,
    login: requireLogin ? _login : null,
    password: requireLogin ? password : null,
  );
}

bool _isLoggedIn(HttpRequest request, String nonce) {
  final header = request.headers.value(HttpHeaders.authorizationHeader);
  if (header == null) {
    return false;
  }

  final fields = {
    for (final match in RegExp(r'(\w+)="?([^",]+)"?').allMatches(header))
      match.group(1)!: match.group(2)!,
  };
  final ha1 = _md5("$_login:monero-rpc:$_password");
  final ha2 = _md5("${request.method}:${request.uri.path}");
  final expected = _md5("$ha1:$nonce:${fields["nc"]}:${fields["cnonce"]}:auth:$ha2");
  return fields["nonce"] == nonce && fields["response"] == expected;
}

void main() {
  setUpAll(() => CakeTor.instance = CakeTorDisabled());

  for (final selfSignedSSL in [false, true]) {
    group(
      selfSignedSSL ? "Monero node with a self-signed certificate" : "Monero node over http",
      () {
        test("is online without a login", () async {
          final node = await _startNode(selfSignedSSL: selfSignedSSL, requireLogin: false);
          expect(await node.requestNode(), isTrue);
        });

        test("is online with the right login", () async {
          final node = await _startNode(selfSignedSSL: selfSignedSSL, requireLogin: true);
          expect(await node.requestNode(), isTrue);
        });

        test("is offline with a wrong login", () async {
          final node = await _startNode(
            selfSignedSSL: selfSignedSSL,
            requireLogin: true,
            password: "wrong",
          );
          expect(await node.requestNode(), isFalse);
        });
      },
    );
  }
}
