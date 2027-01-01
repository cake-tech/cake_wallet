import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  test("defaults to the fixed Pegaroute HTTPS address", () {
    final uri = parsePegarouteBaseUrl();

    expect(uri, Uri.parse("https://api.pegaroute.com"));
    expect(uri.scheme, "https");
  });

  test("accepts an HTTP override with a port", () {
    expect(parsePegarouteBaseUrl("http://127.0.0.1:4000"), Uri.parse("http://127.0.0.1:4000"));
  });

  test("rejects unsupported base URLs", () {
    expect(() => parsePegarouteBaseUrl("ftp://example.com"), throwsArgumentError);
    expect(() => parsePegarouteBaseUrl("https://example.com/path"), throwsArgumentError);
  });
}
