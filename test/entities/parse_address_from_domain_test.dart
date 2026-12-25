import 'package:cake_wallet/core/address_resolver/address_resolver_utils.dart';
import 'package:cake_wallet/core/address_resolver/unstoppable/unstoppable_address_provider.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AddressResolver', () {
    // late MockYatService mockYatService;
    // late MockWalletBase mockWallet;
    // late MockSettingsStore mockSettingsStore;
    // late MockBuildContext mockContext;
    // late AddressResolver addressResolverUtils;
    //
    // setUp(() {
    //   mockYatService = MockYatService();
    //   mockWallet = MockWalletBase();
    //   mockSettingsStore = MockSettingsStore();
    //   mockContext = MockBuildContext();
    //
    //   when(mockWallet.type).thenReturn(WalletType.bitcoin);
    //   when(mockWallet.currency).thenReturn(CryptoCurrency.btc);
    //
    //   addressResolverUtils = AddressResolverUtils(
    //     yatService: mockYatService,
    //     wallet: mockWallet,
    //     settingsStore: mockSettingsStore,
    //   );
    // });

    group('extractAddressByType', () {
      test('extracts Bitcoin address correctly', () {
        final raw =
            'My Bitcoin address is bc1qhg4l43pmq5v5atmtlr7gnwyuxs043cvrut5hkq please use it';
        final result = AddressResolverUtils.extractAddressByType(
          raw: raw,
          type: CryptoCurrency.btc,
        );
        expect(result, 'bc1qhg4l43pmq5v5atmtlr7gnwyuxs043cvrut5hkq');
      });

      test('extracts Ethereum address correctly', () {
        final raw = 'Send ETH to 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 thanks';
        final result = AddressResolverUtils.extractAddressByType(
          raw: raw,
          type: CryptoCurrency.eth,
        );
        expect(result, '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2');
      });

      test('extracts Monero address correctly', () {
        final raw =
            'XMR: 85s6zfxGAkdCN21h566R8EFDSfThxCrFiEkhw3JEtaXN2DDfahABLXTjRj385Ro7om5saGWJG7iuE6EyW5MYcoz93DLvNqh';
        final result = AddressResolverUtils.extractAddressByType(
          raw: raw,
          type: CryptoCurrency.xmr,
        );
        expect(result,
            '85s6zfxGAkdCN21h566R8EFDSfThxCrFiEkhw3JEtaXN2DDfahABLXTjRj385Ro7om5saGWJG7iuE6EyW5MYcoz93DLvNqh');
      });

      test('extracts Bitcoin Cash address correctly', () {
        final raw = 'BCH: bitcoincash:qr2z7dusk64qnq97azhg0u0hlf7qgwwfzyj92jgmqj';
        final result = AddressResolverUtils.extractAddressByType(
          raw: raw,
          type: CryptoCurrency.bch,
        );
        expect(result, 'bitcoincash:qr2z7dusk64qnq97azhg0u0hlf7qgwwfzyj92jgmqj');
      });

      test('extracts Nano address correctly', () {
        final raw = 'NANO: nano_1natrium1o3z5519ifou7xii8crpxpk8y65qmkih8e8bpsjri651oza8imdd';
        final result = AddressResolverUtils.extractAddressByType(
          raw: raw,
          type: CryptoCurrency.nano,
        );
        expect(result, 'nano_1natrium1o3z5519ifou7xii8crpxpk8y65qmkih8e8bpsjri651oza8imdd');
      });

      test('returns null for unsupported currency', () {
        final raw = 'Some text without an address';
        expect(
            () => AddressResolverUtils.extractAddressByType(
                  raw: raw,
                  type: CryptoCurrency.btc,
                ),
            returnsNormally);

        final result = AddressResolverUtils.extractAddressByType(
          raw: raw,
          type: CryptoCurrency.btc,
        );
        expect(result, isNull);
      });

      test('extracts monero address from URI', () {
        final raw =
            'monero_wallet:467iotZU5tvG26k2xdZWkJ7gwATFVhfbuV3yDoWx5jHoPwxEi4f5BuJQwkP6GpCb1sZvUVB7nbSkgEuW8NKrh9KKRRga5qz?spend_key=029c559cd7669f14e91fd835144916009f8697ab5ac5c7f7c06e1ff869c17b0b&view_key=afaf646edbff3d3bcee8efd3383ffe5d20c947040f74e1110b70ca0fbb0ef90d';
        final result = AddressResolverUtils.extractAddressByType(
            raw: raw, type: CryptoCurrency.xmr, requireSurroundingWhitespaces: false);
        expect(result,
            '467iotZU5tvG26k2xdZWkJ7gwATFVhfbuV3yDoWx5jHoPwxEi4f5BuJQwkP6GpCb1sZvUVB7nbSkgEuW8NKrh9KKRRga5qz');
      });

      test('extracts monero address from Tweet', () {
        final raw = '''
#XMR
89bH6i3ftaWSWuPJJYSQuuApWJ8xzinCEbbnAXN1Z3mGGUuAFdpBUg82R9MvJDSheJ6kW2dyMQEFUGM4tsZqRb2Q75UXqvc

#BTC Silent Payments 
sp1qq0avpawwjg4l66p6lqafj0vlvm6rlhdc6qt0r6dfual835vhs3gvkq63pechaqezvn7j7uj2jucwj5k7nenpw2r86wf42xv6wqdvxuk5rggrul45

#LTC MWEB
ltcmweb1qq0at62jjucmawxp78qutn0cqwkwahcfx7fxls0r2ma5llg5w6wyy2qe20gxa3rku2658j88zg9d2j4ttpw35k0a5nrg93h5nq3wyvkcgwc3q4dgc
        ''';
        final resultXmr =
            AddressResolverUtils.extractAddressByType(raw: raw, type: CryptoCurrency.xmr);
        expect(resultXmr,
            '89bH6i3ftaWSWuPJJYSQuuApWJ8xzinCEbbnAXN1Z3mGGUuAFdpBUg82R9MvJDSheJ6kW2dyMQEFUGM4tsZqRb2Q75UXqvc');
        final resultBtc =
            AddressResolverUtils.extractAddressByType(raw: raw, type: CryptoCurrency.btc);
        expect(resultBtc,
            'sp1qq0avpawwjg4l66p6lqafj0vlvm6rlhdc6qt0r6dfual835vhs3gvkq63pechaqezvn7j7uj2jucwj5k7nenpw2r86wf42xv6wqdvxuk5rggrul45');
        final resultLtc =
            AddressResolverUtils.extractAddressByType(raw: raw, type: CryptoCurrency.ltc);
        expect(resultLtc,
            'ltcmweb1qq0at62jjucmawxp78qutn0cqwkwahcfx7fxls0r2ma5llg5w6wyy2qe20gxa3rku2658j88zg9d2j4ttpw35k0a5nrg93h5nq3wyvkcgwc3q4dgc');
      });

      // test('throws exception for unexpected token', () {
      //   // Create a custom crypto currency that won't have a pattern
      //   final customCurrency = CryptoCurrency('CUSTOM', 'Custom');
      //   expect(() => AddressResolverUtils.extractAddressByType(
      //     raw: 'Some text',
      //     type: customCurrency,
      //   ), throwsException);
      // });
    });
    //
    // group('isEmailFormat', () {
    //   test('returns true for valid email format', () {
    //     expect(addressResolverUtils.isEmailFormat('user@example.com'), isTrue);
    //     expect(addressResolverUtils.isEmailFormat('name.surname@domain.co.uk'), isTrue);
    //     expect(addressResolverUtils.isEmailFormat('user123@subdomain.example.org'), isTrue);
    //   });
    //
    //   test('returns false for invalid email format', () {
    //     expect(addressResolverUtils.isEmailFormat('user@'), isFalse);
    //     expect(addressResolverUtils.isEmailFormat('@domain.com'), isFalse);
    //     expect(addressResolverUtils.isEmailFormat('user@domain'), isFalse);
    //     expect(addressResolverUtils.isEmailFormat('user.domain.com'), isFalse);
    //     expect(addressResolverUtils.isEmailFormat('user@domain@com'), isFalse);
    //     expect(addressResolverUtils.isEmailFormat('bc1qhg4l43pmq5v5atmtlr7gnwyuxs043cvrut5hkq'), isFalse);
    //   });
    // });
    //
    // group('resolve', () {
    //   test('returns ParsedAddress with original text when no resolution is possible', () async {
    //     final text = 'bc1qhg4l43pmq5v5atmtlr7gnwyuxs043cvrut5hkq';
    //     final result = await addressResolverUtils.resolve(mockContext, text, CryptoCurrency.btc);
    //
    //     expect(result, isA<ParsedAddress>());
    //     expect(result.addresses, [text]);
    //   });
    //
    //   // Note: More comprehensive tests for the resolve method would require
    //   // mocking all the external services and APIs that the method calls.
    //   // This would be quite extensive and would require setting up mock
    //   // responses for each type of address resolution.
    // });

    group('unstoppableDomains', () {
      test('contains expected TLDs', () {
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('crypto'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('eth'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('bitcoin'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('x'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('wallet'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('bio'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('energy'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('gold'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('support'));
        expect(UnstoppableAddressProvider.unstoppableDomains, contains('town'));
      });

      test('canHandle accepts the new TLDs', () {
        final provider = UnstoppableAddressProvider();
        expect(provider.canHandle('name.town'), isTrue);
        expect(provider.canHandle('name.gold'), isTrue);
        expect(provider.canHandle('name.energy'), isTrue);
        expect(provider.canHandle('name.bio'), isTrue);
        expect(provider.canHandle('name.support'), isTrue);
        expect(provider.canHandle('NAME.TOWN'), isTrue);
        expect(provider.canHandle('  name.town  '), isTrue);
        expect(provider.canHandle('sub.name.town'), isTrue);
      });

      test('canHandle rejects emails and malformed domains', () {
        final provider = UnstoppableAddressProvider();
        expect(provider.canHandle('alice@foo.bio'), isFalse);
        expect(provider.canHandle('name.town.'), isFalse);
        expect(provider.canHandle('a..town'), isFalse);
        expect(provider.canHandle('.town'), isFalse);
        expect(provider.canHandle('na me.town'), isFalse);
        expect(provider.canHandle('name.notatld'), isFalse);
      });

      test('extractUnstoppableDomain extracts a domain from text', () {
        expect(
          AddressResolverUtils.extractUnstoppableDomain('pay name.gold please'),
          'name.gold',
        );
        expect(AddressResolverUtils.extractUnstoppableDomain('NAME.TOWN'), 'name.town');
        expect(
          AddressResolverUtils.extractUnstoppableDomain('x.townhouse or y.town'),
          'y.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('pay name.town.'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('pay name.town. Thanks'),
          'name.town',
        );
      });

      test('extractUnstoppableDomain allows Unicode punctuation boundaries', () {
        // Curly quotes, guillemets, Unicode spaces, dashes and CJK sentence
        // punctuation can never occur inside a domain label, so they are
        // safe boundaries on both sides.
        expect(
          AddressResolverUtils.extractUnstoppableDomain('pay “name.town” please'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('«name.town»'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('pay\u00A0name.town\u00A0please'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('name.town—thanks'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('《name.town》'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('name.town、thanks'),
          'name.town',
        );
        expect(
          AddressResolverUtils.extractUnstoppableDomain('pay name.town.”'),
          'name.town',
        );
      });

      test('extractUnstoppableDomain has no false positives', () {
        expect(AddressResolverUtils.extractUnstoppableDomain('x.townhouse'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('my_name.town'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('sub.name.town'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('ñame.town'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('alice@foo.bio'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town.evil.com'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town@evil.com'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town_foo'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.townñ'), '');
        // A '.' followed by a label character is a longer domain, not a
        // sentence-ending period, whatever that character is.
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town.ñ'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town._x'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town.-x'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town.中文'), '');
        // Non-ASCII letters and emoji can continue a label (IDN and emoji
        // domains), and U+3002 is a label separator to IDNA, so none of
        // them is a safe boundary.
        expect(AddressResolverUtils.extractUnstoppableDomain('中文name.town'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town中文'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town😀'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('😀name.town'), '');
        expect(AddressResolverUtils.extractUnstoppableDomain('name.town。evil'), '');
      });
    });
  });
}
