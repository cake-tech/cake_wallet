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
const _btc = "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq";
const _ltc = "LfWAqhkk8oqngcTbqajsDixQ17VHLXnTKq";
const _sol = "7ZmvpTUhQ4JmZVCkYkUDa8qg3hkTJ6dQ5mY2yq4CMK2z";
const _btcLegacy = "1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa";
const _bch = "bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a";

/// Sends every request to the local server on [port], whatever host it was meant for.
class _LocalServer extends HttpOverrides {
  _LocalServer(this.port);

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = ((uri, proxyHost, proxyPort) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, port))
        // Connect straight to the local server, even when a proxy is set in the environment.
        ..findProxy = ((_) => "DIRECT");
}

class _Wallet extends Fake implements WalletBase {}

/// Looks up the [currency] address of a Mastodon account with the given profile.
Future<String?> _resolve({
  CryptoCurrency currency = CryptoCurrency.xmr,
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
      currencies: [currency],
      wallet: _Wallet(),
    ),
    _LocalServer(server.port),
  );
  return parsed.isEmpty ? null : parsed.single.parsedAddressByCurrencyMap[currency];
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

    expect(await _resolve(fields: [blog, _field("Donate XMR", _xmr1)]), _xmr1);
    expect(await _resolve(fields: [_field("XMR", "<span>$_xmr1</span>"), blog]), _xmr1);
    expect(await _resolve(fields: [blog]), isNull);
  });

  test("prefers an address in the bio or a pinned post over one in the fields", () async {
    final fields = [_field("XMR", _xmr1)];

    expect(await _resolve(fields: fields, bio: "<p>XMR: $_xmr2</p>"), _xmr2);
    expect(await _resolve(fields: fields, pinnedPost: "<p>XMR<br />$_xmr2</p>"), _xmr2);
  });

  test("still reads the bio when the server sends no fields", () async {
    expect(await _resolve(bio: "<p>XMR: $_xmr2</p>"), _xmr2);
  });

  test("reads a field only for the coin its label names", () async {
    final ltc = _field("LTC", _ltc);
    final btc = _field("Bitcoin", _btc);

    expect(await _resolve(currency: CryptoCurrency.btc, fields: [ltc, btc]), _btc);
    expect(await _resolve(currency: CryptoCurrency.btc, fields: [ltc]), isNull);
    expect(await _resolve(currency: CryptoCurrency.ltc, fields: [ltc, btc]), _ltc);
    expect(await _resolve(currency: CryptoCurrency.btc, fields: [_field("Bitcoin Cash", _btc)]),
        isNull);
  });

  test("does not take an ordinary word for a Solana address", () async {
    final words = [_field("Pronouns", "they"), _field("Location", "Germany")];

    expect(await _resolve(currency: CryptoCurrency.sol, fields: words), isNull);
    expect(await _resolve(currency: CryptoCurrency.sol, fields: [_field("Solana", "Rust")]), isNull);
    expect(
      await _resolve(currency: CryptoCurrency.sol, fields: [...words, _field("SOL", _sol)]),
      _sol,
    );
  });

  test("passes over an address of another coin that the label also names", () async {
    expect(
      await _resolve(currency: CryptoCurrency.btc, fields: [_field("BTC/LTC", _ltc)]),
      isNull,
    );
    expect(await _resolve(currency: CryptoCurrency.ltc, fields: [_field("BTC/LTC", _ltc)]), _ltc);

    final both = _field("BTC/LTC", "$_ltc $_btc");
    expect(await _resolve(currency: CryptoCurrency.btc, fields: [both]), _btc);
    expect(await _resolve(currency: CryptoCurrency.ltc, fields: [both]), _ltc);

    expect(
      await _resolve(currency: CryptoCurrency.sol, fields: [_field("Solana BTC", _btcLegacy)]),
      isNull,
    );
    expect(
      await _resolve(currency: CryptoCurrency.sol, fields: [_field("Solana BTC", _sol)]),
      _sol,
    );
    expect(await _resolve(currency: CryptoCurrency.btc, fields: [_field("BTC", _btc)]), _btc);
  });

  test("reads a Bitcoin Cash address written in capitals", () async {
    expect(
      await _resolve(currency: CryptoCurrency.bch, fields: [_field("BCH", _bch.toUpperCase())]),
      _bch,
    );
    expect(await _resolve(currency: CryptoCurrency.bch, fields: [_field("BCH", _bch)]), _bch);
  });
}
