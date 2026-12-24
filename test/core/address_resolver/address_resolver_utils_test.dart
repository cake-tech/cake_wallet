import "package:cake_wallet/core/address_resolver/address_resolver_utils.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";

const _sol = "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU";
const _btc = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4";
const _ltcAddresses = [
  "ltc1qw508d6qejxtdg4y5r3zarvary0c5xw7kgmn4n9",
  "LVuDpNCSSj6pQ7t9Pv6d6sUkLKoqDEVUnJ",
  "MJaRnao1s62a2zAKSkmG582KbLKianqb7v",
  "ltcmweb1qq0at62jjucmawxp78qutn0cqwkwahcfx7fxls0r2ma5llg5w6wyy2qe20gxa3rku2658j88zg9d2j4ttpw35k0a5nrg93h5nq3wyvkcgwc3q4dgc",
];

void main() {
  // Text is matched with surrounding whitespace, except for the location on a Twitter profile.
  for (final whitespace in [true, false]) {
    group("extractAddressByType with requireSurroundingWhitespaces: $whitespace", () {
      String? extract(String raw, CryptoCurrency type) => AddressResolverUtils.extractAddressByType(
        raw: raw,
        type: type,
        requireSurroundingWhitespaces: whitespace,
      );

      test("does not take a word for a Solana address", () {
        expect(extract("Berlin based dev", CryptoCurrency.sol), isNull);
        expect(extract("Berlin based dev, SOL: $_sol", CryptoCurrency.sol), _sol);
      });

      test("does not take a longer string for a Solana address", () {
        expect(extract("$_sol$_sol", CryptoCurrency.sol), isNull);
      });

      test("does not take a Litecoin address for a Bitcoin address", () {
        for (final ltc in _ltcAddresses) {
          expect(extract("LTC: $ltc", CryptoCurrency.btc), isNull);
          expect(extract("LTC: $ltc BTC: $_btc", CryptoCurrency.btc), _btc);
        }
      });

      test("finds a Litecoin address after other text", () {
        for (final ltc in _ltcAddresses) {
          expect(extract("BTC: $_btc LTC: $ltc", CryptoCurrency.ltc), ltc);
        }
      });

      test("finds every kind of Bitcoin address", () {
        for (final btc in [
          _btc,
          "1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH",
          "3CNHUhP3uyB9EUtRLsmvFUmvGdjGdkTxJw",
          "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0",
          "bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3",
          "sp1qq0avpawwjg4l66p6lqafj0vlvm6rlhdc6qt0r6dfual835vhs3gvkq63pechaqezvn7j7uj2jucwj5k7nenpw2r86wf42xv6wqdvxuk5rggrul45",
        ]) {
          expect(extract("BTC: $btc", CryptoCurrency.btc), btc);
        }
      });
    });
  }
}
