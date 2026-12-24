import "dart:convert";
import "dart:io";

import "package:cake_wallet/core/address_resolver/mastodon/mastodon_address_provider.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:cw_core/wallet_base.dart";
import "package:flutter_test/flutter_test.dart";

const _xmr1 =
    "888tNkZrPN6JsEgekjMnABU4TBzc2Dt29EPAvkRxbANsAnjyPbb3iQ1YBRk1UXcdRsiKc9dhwMVgN5S9cQUiyoogDavup3H";
const _xmr2 =
    "85s6zfxGAkdCN21h566R8EFDSfThxCrFiEkhw3JEtaXN2DDfahABLXTjRj385Ro7om5saGWJG7iuE6EyW5MYcoz93DLvNqh";

/// Sends every request to the local server on [port], whatever host it was meant for.
class _LocalServer extends HttpOverrides {
  _LocalServer(this.port);

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (uri, proxyHost, proxyPort) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, port);
}

class _Wallet extends Fake implements WalletBase {}

/// Looks up the Monero address of a Mastodon account with the given profile.
Future<String?> _resolveXmr({
  String bio = "<p>Hello!</p>",
  List<Map<String, String?>>? fields,
  String? pinnedPost,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    final body = request.uri.path == "/api/v1/accounts/lookup"
        ? {"id": "1", "username": "alice", "acct": "alice", "note": bio, "fields": ?fields}
        : [
            if (pinnedPost != null) {"id": "2", "content": pinnedPost},
          ];
    request.response.headers.contentType = ContentType.json;
    request.response.write(json.encode(body));
    await request.response.close();
  });

  final parsed = await HttpOverrides.runWithHttpOverrides(
    () => MastodonAddressProvider().resolve(
      query: "@alice@mastodon.example",
      currencies: [CryptoCurrency.xmr],
      wallet: _Wallet(),
    ),
    _LocalServer(server.port),
  );
  return parsed.isEmpty ? null : parsed.single.parsedAddressByCurrencyMap[CryptoCurrency.xmr];
}

Map<String, String?> _field(String name, String value) => {
  "name": name,
  "value": value,
  "verified_at": null,
};

void main() {
  setUpAll(() => CakeTor.instance = CakeTorDisabled());

  test("finds an address in the profile fields", () async {
    final blog = _field("Blog", '<a href="https://example.com/" rel="me">example.com</a>');

    expect(await _resolveXmr(fields: [blog, _field("Donate XMR", _xmr1)]), _xmr1);
    expect(await _resolveXmr(fields: [_field("XMR", "<span>$_xmr1</span>"), blog]), _xmr1);
    expect(await _resolveXmr(fields: [blog]), isNull);
  });

  test("prefers an address in the bio or a pinned post over one in the fields", () async {
    final fields = [_field("XMR", _xmr1)];

    expect(await _resolveXmr(fields: fields, bio: "<p>XMR: $_xmr2</p>"), _xmr2);
    expect(await _resolveXmr(fields: fields, pinnedPost: "<p>XMR<br />$_xmr2</p>"), _xmr2);
  });

  test("still reads the bio when the server sends no fields", () async {
    expect(await _resolveXmr(bio: "<p>XMR: $_xmr2</p>"), _xmr2);
  });
}
