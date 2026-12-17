import 'package:cake_wallet/core/address_validator.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cw_core/crypto_currency.dart';
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/evm_network.dart";
import "package:cw_core/wallet_type.dart";
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AddressValidator', () {
    setUpAll(() {
      S.current = S();
    });
    group('getPattern', () {
      test('returns correct pattern for Bitcoin', () {
        final pattern = AddressValidator.getPattern(CryptoCurrency.btc);
        expect(pattern, isNotEmpty);
        expect(pattern, contains("bc1q[ac-hj-np-z02-9]{25,39}"));
      });

      test('returns correct pattern for Ethereum', () {
        final pattern = AddressValidator.getPattern(CryptoCurrency.eth);
        expect(pattern, isNotEmpty);
        expect(pattern, contains('0x[0-9a-zA-Z]+'));
      });

      test('returns correct pattern for Monero', () {
        final pattern = AddressValidator.getPattern(CryptoCurrency.xmr);
        expect(pattern, isNotEmpty);
        expect(pattern, contains('4[0-9a-zA-Z]{94}|8[0-9a-zA-Z]{94}|[0-9a-zA-Z]{106}'));
      });

      test('returns correct pattern for Litecoin', () {
        final pattern = AddressValidator.getPattern(CryptoCurrency.ltc);
        expect(pattern, isNotEmpty);
        expect(pattern, contains("ltc1q[ac-hj-np-z02-9]{25,39}"));
        expect(pattern, contains("(ltc|t)mweb1q[ac-hj-np-z02-9]{90,120}"));
      });

      test('returns empty string for unknown currency', () {
        final pattern = AddressValidator.getPattern(CryptoCurrency.btcln);
        expect(pattern, isNotEmpty);
      });
    });

    group('getLength', () {
      test('returns correct length for Bitcoin', () {
        final length = AddressValidator.getLength(CryptoCurrency.btc);
        expect(length, isNull);
      });

      test('returns correct length for Ethereum', () {
        final length = AddressValidator.getLength(CryptoCurrency.eth);
        expect(length, equals([42]));
      });

      test('returns correct length for Monero', () {
        final length = AddressValidator.getLength(CryptoCurrency.xmr);
        expect(length, isNull);
      });

      test('returns correct length for Dash', () {
        final length = AddressValidator.getLength(CryptoCurrency.dash);
        expect(length, equals([34]));
      });
    });

    group('getAddressFromStringPattern', () {
      test('returns correct pattern for Bitcoin', () {
        final pattern = AddressValidator.getAddressFromStringPattern(CryptoCurrency.btc);
        expect(pattern, isNotNull);
        expect(pattern, contains('(bc|tb)1q'));
      });

      test('returns correct pattern for Ethereum', () {
        final pattern = AddressValidator.getAddressFromStringPattern(CryptoCurrency.eth);
        expect(pattern, isNotNull);
        expect(pattern, contains('0x[0-9a-zA-Z]+'));
      });

      test('returns correct pattern for Monero', () {
        final pattern = AddressValidator.getAddressFromStringPattern(CryptoCurrency.xmr);
        expect(pattern, isNotNull);
        expect(pattern, contains('(4[0-9a-zA-Z]{94})'));
      });

      test('returns null for unsupported currency', () {
        final pattern = AddressValidator.getAddressFromStringPattern(CryptoCurrency.dash);
        expect(pattern, isNull);
      });
    });
    // 0.000058158099999999995 BTC
    group('validation', () {
      test('validates valid Bitcoin address', () {
        final validator = AddressValidator(type: CryptoCurrency.btc);
        expect(validator.isValid('bc1qhg4l43pmq5v5atmtlr7gnwyuxs043cvrut5hkq'), isTrue);
        expect(validator.isValid('3AD1Btx1MzYGmdpNpeujCfuvU5SsU2LX88'), isTrue);
        expect(validator.isValid('1HARAhFcvz8ZQp5MhnLFeUynC4bkha3Hv8'), isTrue);
      });

      test('rejects invalid Bitcoin address', () {
        final validator = AddressValidator(type: CryptoCurrency.btc);
        expect(validator.isValid('invalid_address'), isFalse);
        expect(validator.isValid('bc1qhg4l43pmq5v5atmtlr7gnwyuxs043CakeWallet'), isFalse);
      });

      test('validates valid Ethereum address', () {
        final validator = AddressValidator(type: CryptoCurrency.eth);
        expect(validator.isValid('0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2'),
            isTrue); // WETH contract
      });

      test('rejects invalid Ethereum address', () {
        final validator = AddressValidator(type: CryptoCurrency.eth);
        expect(validator.isValid('invalid_address'), isFalse);
        expect(
            validator.isValid('0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc'), isFalse); // Too short
        expect(validator.isValid('C02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2'),
            isFalse); // Missing 0x prefix
      });

      test("validates new stablecoins on EVM networks", () {
        const address = "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2";
        for (final currency in [
          CryptoCurrency.usdsEth,
          CryptoCurrency.usd1Bsc,
          CryptoCurrency.eurcBase,
          CryptoCurrency.usdtPlasma,
          CryptoCurrency.usddEth,
        ]) {
          final validator = AddressValidator(type: currency);
          expect(validator.isValid(address), isTrue, reason: currency.toString());
          expect(
            validator.isValid(address.replaceRange(0, 2, "zz")),
            isFalse,
            reason: currency.toString(),
          );
          expect(
            validator.isValid(address.substring(0, address.length - 1)),
            isFalse,
            reason: currency.toString(),
          );
        }
      });

      test("validates Aptos and Sui stablecoin addresses", () {
        const aptosAddress = "0xeeff357ea5c1a4e7bc11b2b17ff2dc2dcca69750bfef1e1ebcaccf8c8018175b";
        const suiAddress = "0xbc33e6e4818f9f2ef77d020b35c24be738213e64d9e58839ee7b4222029610de";
        for (final currency in [
          CryptoCurrency.usdtApt,
          CryptoCurrency.usdcApt,
          CryptoCurrency.usd1Apt,
          CryptoCurrency.usdcSui,
        ]) {
          final address = currency == CryptoCurrency.usdcSui ? suiAddress : aptosAddress;
          final validator = AddressValidator(type: currency);
          expect(validator.isValid(address), isTrue, reason: currency.toString());
          expect(
            validator.isValid(address.replaceRange(2, 3, "g")),
            isFalse,
            reason: currency.toString(),
          );
          expect(validator.isValid(address.substring(1)), isFalse, reason: currency.toString());
        }
      });

      test("validates Algorand stablecoin addresses", () {
        const address = "4H5UNRBJ2Q6JENAXQ6HNTGKLKINP4J4VTQBEPK5F3I6RDICMZBPGNH6KD4";
        final badChecksum = address.replaceRange(address.length - 1, address.length, "Y");
        final validator = AddressValidator(type: CryptoCurrency.usdcAlgo);
        expect(validator.isValid(address), isTrue);
        expect(validator.isValid(badChecksum), isFalse);
        expect(validator.isValid(address.replaceRange(0, 1, "0")), isFalse);
        expect(validator.isValid(address.substring(1)), isFalse);
      });

      test("validates Stellar stablecoin addresses", () {
        const address = "GDJ4JZXZELZD737NVFORH4PSSQDWFDZTKW3AIDKHYQG23ZXBPDGGQBJK";
        final validator = AddressValidator(type: CryptoCurrency.usdcXlm);
        expect(validator.isValid(address), isTrue);
        expect(validator.isValid(address.replaceRange(0, 1, "_")), isFalse);
        expect(validator.isValid(address.substring(1)), isFalse);
      });

      test("validates TON addresses", () {
        const bounceable = "EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs";
        const nonBounceable = "UQDKbjIcfM6ezt8KjKJJLshZJJSqX7XOA4ff+W72r5gqPuwA";
        const testnet = "0QDKbjIcfM6ezt8KjKJJLshZJJSqX7XOA4ff-W72r5gqPleK";
        final badChecksum = bounceable.replaceRange(bounceable.length - 1, bounceable.length, "t");
        for (final currency in [
          CryptoCurrency.ton,
          CryptoCurrency.usdtTon,
          CryptoCurrency.usdeTon,
        ]) {
          final validator = AddressValidator(type: currency);
          expect(validator.isValid(bounceable), isTrue, reason: currency.toString());
          expect(validator.isValid(nonBounceable), isTrue, reason: currency.toString());
          expect(validator.isValid(badChecksum), isFalse, reason: currency.toString());
          expect(validator.isValid(testnet), isFalse, reason: currency.toString());
          expect(validator.isValid(bounceable.substring(1)), isFalse, reason: currency.toString());
          expect(
            validator.isValid("0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2"),
            isFalse,
            reason: currency.toString(),
          );
        }
      });

      test("validates NEAR named and implicit accounts", () {
        for (final currency in [CryptoCurrency.near, CryptoCurrency.usdtNear]) {
          final validator = AddressValidator(type: currency);
          for (final account in [
            "aurora.near",
            "user_1.tg",
            "a1-b2.c3.near",
            "98793cd91a3f870fb126f66285808c7e094afcfc4eda8a970f6648cdf0dbd6de",
            "0x85f17cf997934a597031b2e18a9ab6ebd4b9f6a4",
          ]) {
            expect(validator.isValid(account), isTrue, reason: "$currency $account");
          }
          for (final account in [
            "Aurora.near",
            "a",
            "aurora..near",
            "aurora.near.",
            "-aurora.near",
            "alice@fiotestnet",
            "aurora near",
            "${"a" * 60}.near",
          ]) {
            expect(validator.isValid(account), isFalse, reason: "$currency $account");
          }
        }
      });

      test('validates valid Monero address', () {
        final validator = AddressValidator(type: CryptoCurrency.xmr);
        expect(
            validator.isValid(
                '85s6zfxGAkdCN21h566R8EFDSfThxCrFiEkhw3JEtaXN2DDfahABLXTjRj385Ro7om5saGWJG7iuE6EyW5MYcoz93DLvNqh'),
            isTrue);
      });

      test('rejects invalid Monero address', () {
        final validator = AddressValidator(type: CryptoCurrency.xmr);
        expect(validator.isValid('invalid_address'), isFalse);
        expect(
            validator.isValid(
                '85s6zfxGAkdCN21h566R8EFDSfThxCrFiEkhw3JEtaXN2DDfahABLXTjRj385Ro7om5saGWJG7iuE6EyW5MYcoz93DLvNq'),
            isFalse); // Too short
      });

      test('validates valid Litecoin address', () {
        final validator = AddressValidator(type: CryptoCurrency.ltc);
        expect(validator.isValid('ltc1qzvxlvlk8wsmue0np20eh3d3qxsusx9jstf8qw8'), isTrue);
        expect(
            validator.isValid(
                'ltcmweb1qqt9hqch2d0vfdsvt4tf27gullem2tcd57xxrvta9xwvfmwdkn4927q6d8sq6ftw7lkqdkr5g36eqn7w06edgq8tz7gy0nv5d4lhajctkzuath23a'),
            isTrue);
      });

      test('rejects invalid Litecoin address', () {
        final validator = AddressValidator(type: CryptoCurrency.ltc);
        expect(validator.isValid('invalid_address'), isFalse);
        expect(validator.isValid('ltc1qzvxlvlk8wsmue0np20eh3d3qxsusxCakeWallet'), isFalse);
      });

      test("validates a Lightning invoice with or without the lightning scheme", () {
        const invoice =
            "lnbc10n1p5exazppp5szh273r6nzvwydzsdlg0ws0vhxwnc6nqtqt4sjt0vu6x6l8t5csqdqqcqzzsxqrrsssp5nkup6uht7xlfqaj8lxpe5kx0ejum9p4pvv3nlnndr9ykzge3393s9qxpqysgqufh05a7qs0ezeckvmh7tjkr9ngng96nq274twg20z45ysp7afpdrttm2ky73cpjwpjqsmtzzd79w6lyvszgmkanwn8mj0jcfunrwv3qprg3z3j";
        final validator = AddressValidator(type: CryptoCurrency.btcln);

        expect(validator.isValid(invoice), isTrue);
        expect(validator.isValid("lightning:$invoice"), isTrue);
        expect(validator.isValid(invoice.toUpperCase()), isTrue);
        expect(validator.isValid("LIGHTNING:${invoice.toUpperCase()}"), isTrue);
        expect(validator.isValid("Lightning:$invoice"), isTrue);
        expect(validator.isValid("bitcoin:$invoice"), isFalse);
      });
    });

    group('silentPaymentAddressPatternMainnet', () {
      test('returns a non-empty pattern', () {
        final pattern = AddressValidator.silentPaymentAddressPatternMainnet;
        expect(pattern, isNotEmpty);
      });
    });

    group('silentPaymentAddressPatternTestnet', () {
      test('returns a non-empty pattern', () {
        final pattern = AddressValidator.silentPaymentAddressPatternTestnet;
        expect(pattern, isNotEmpty);
      });
    });

    group('mWebAddressPattern', () {
      test('returns a non-empty pattern', () {
        final pattern = AddressValidator.mWebAddressPattern;
        expect(pattern, isNotEmpty);
      });
    });

    group("an added network's native", () {
      // OP Mainnet as an added network, its tag matches no case in the validator
      const opChainId = 10;
      final opNative = AddedNetworkCurrency(
        EvmNetwork(
          chainId: opChainId,
          name: "OP Mainnet",
          symbol: "ETH",
          decimals: 18,
          tag: "OETH",
          rpcUrl: "https://rpc.example",
        ),
      );
      final evmAddress = "0x${"a" * 40}";

      setUp(() => EvmNativeCurrencies.register(opChainId, opNative, WalletType.evm));

      tearDown(() => EvmNativeCurrencies.unregister(opChainId));

      test("takes the same address rules as Ethereum's ETH", () {
        expect(AddressValidator.getPattern(opNative),
            AddressValidator.getPattern(CryptoCurrency.eth));
        expect(AddressValidator.getLength(opNative), [42]);
        expect(AddressValidator.getAddressFromStringPattern(opNative),
            AddressValidator.getAddressFromStringPattern(CryptoCurrency.eth));
      });

      test("accepts an EVM address and refuses a short one or one without 0x", () {
        final validator = AddressValidator(type: opNative);

        expect(validator.isValid(evmAddress), isTrue);
        expect(validator.isValid("0xabc"), isFalse);
        expect(validator.isValid("ab${"a" * 40}"), isFalse);
        expect(validator.isValid("vitalik.eth"), isFalse);
      });

      test("BNB is checked like the other EVM natives", () {
        expect(
          AddressValidator.getPattern(CryptoCurrency.bnb),
          AddressValidator.getPattern(CryptoCurrency.eth),
        );
        expect(
          AddressValidator.getAddressFromStringPattern(CryptoCurrency.bnb),
          AddressValidator.getAddressFromStringPattern(CryptoCurrency.eth),
        );

        final validator = AddressValidator(type: CryptoCurrency.bnb);
        expect(validator.isValid("0x${"a" * 40}"), isTrue);
        expect(validator.isValid("T${"a" * 41}"), isFalse);
      });
    });
  });
}
