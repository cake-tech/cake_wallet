import 'package:bitcoin_base/bitcoin_base.dart'
    show BitcoinAddressUtils, BitcoinNetwork, LitecoinNetwork;
import 'package:blockchain_utils/blockchain_utils.dart' show SolAddrDecoder;
import 'package:cake_wallet/core/address_resolver/address_lookup_provider.dart';
import 'package:cake_wallet/core/address_resolver/address_resolver_utils.dart';
import 'package:cake_wallet/core/address_resolver/address_sources.dart';
import 'package:cake_wallet/core/address_resolver/mastodon/mastodon_api.dart';
import 'package:cake_wallet/core/address_resolver/mastodon/mastodon_user.dart';
import 'package:cake_wallet/core/address_resolver/parsed_address.dart';
import 'package:cake_wallet/core/address_validator.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_base.dart';

class MastodonAddressProvider extends AddressLookupProvider {
  @override
  AddressSource get source => AddressSource.mastodon;

  @override
  List<CryptoCurrency> get supportedCurrencies => AddressValidator.reliableValidateCurrencies;

  @override
  bool isEnabled(SettingsStore settingsStore) => settingsStore.lookupsMastodon;

  @override
  bool canHandle(String query) =>
      query.startsWith('@') &&
      query.contains('@', 1) &&
      query.contains('.', 1); // Mastodon handle example: @username@hostname.xxx

  @override
  Future<List<ParsedAddress>> resolve({
    required String query,
    required List<CryptoCurrency> currencies,
    required WalletBase wallet,
  }) async {
    try {
      final subText = query.substring(1); // Remove '@' from the beginning of the handle
      final hostNameIndex = subText.indexOf('@');
      if (hostNameIndex <= 0 || hostNameIndex == subText.length - 1) return [];

      final userName = subText.substring(0, hostNameIndex);
      final hostName = subText.substring(hostNameIndex + 1);

      final result = <CryptoCurrency, String>{};

      final mastodonUser = await MastodonAPI.lookupUserByUserName(
        userName: userName,
        apiHost: hostName,
      );
      if (mastodonUser == null) return [];

      // Read first, so that an address in the bio or a pinned post still takes precedence.
      for (final currency in currencies) {
        final address = _addressFromFields(mastodonUser.fields, currency);
        if (address != null) {
          result[currency] = address;
        }
      }

      final bio = AddressResolverUtils.stripHtmlTags(mastodonUser.note);
      result.addAll(
        AddressResolverUtils.extractAddressesFromText(
          raw: bio,
          currencies: currencies,
        ),
      );

      final pinnedPosts = await MastodonAPI.getPinnedPosts(
        userId: mastodonUser.id,
        apiHost: hostName,
      );

      if (pinnedPosts.isNotEmpty) {
        final pinnedPostsText = pinnedPosts
            .map((item) => AddressResolverUtils.stripHtmlTags(item.content))
            .where((text) => text.isNotEmpty)
            .join('\n');

        result.addAll(
          AddressResolverUtils.extractAddressesFromText(
            raw: pinnedPostsText,
            currencies: currencies,
          ),
        );
      }

      if (result.isEmpty) return [];

      return [
        ParsedAddress(
          parsedAddressByCurrencyMap: result,
          addressSource: AddressSource.mastodon,
          handle: query,
          profileImageUrl: mastodonUser.profileImageUrl,
          profileName: mastodonUser.username,
        ),
      ];
    } catch (e) {
      printV('[address resolver] Error resolving Mastodon address: $e');
      return [];
    }
  }

  // Returns the address for [currency] from the first profile field labelled with that coin.
  // The shared patterns can't tell some coins apart (a Litecoin address matches the Bitcoin
  // pattern, and the Solana pattern matches any base58 word), so a field is only read for the
  // coin its label names, such as "BTC" or "Donate Bitcoin". When the label names other coins
  // too, as in "BTC/LTC", an address that belongs to one of those is passed over.
  static String? _addressFromFields(List<MastodonProfileField> fields, CryptoCurrency currency) {
    final lengths = AddressValidator.getLength(currency);
    final pattern = AddressValidator.getAddressFromStringPattern(currency);
    if (pattern == null) {
      return null;
    }
    // Lookarounds instead of BEFORE_REGEX and AFTER_REGEX, so that two addresses with one space
    // between them are both found. Some patterns (Litecoin's) take the space after the address
    // themselves, so a match may also end in one.
    final candidates = RegExp(
      "(?<=^|\\s)(?:$pattern)(?:(?=\$|\\s)|(?<=\\s))",
      multiLine: true,
      caseSensitive: false,
    );

    for (final field in fields) {
      if (!_labelNames(field.name, currency)) {
        continue;
      }
      final otherCoins = _otherCoinsNamed(field.name, currency);

      for (final match in candidates.allMatches(AddressResolverUtils.stripHtmlTags(field.value))) {
        var address =
            AddressResolverUtils.extractAddressByType(raw: match.group(0)!, type: currency);
        if (address == null || address.isEmpty) {
          continue;
        }
        if (currency == CryptoCurrency.bch) {
          address = _lowercaseCashAddr(address);
        }
        if (lengths != null && !lengths.contains(address.length)) {
          continue;
        }
        if (otherCoins.any((other) => _isAddressOf(address!, other))) {
          continue;
        }

        return address;
      }
    }

    return null;
  }

  // The other coins that [label] names, besides [currency].
  static List<CryptoCurrency> _otherCoinsNamed(String label, CryptoCurrency currency) =>
      AddressValidator.reliableValidateCurrencies
          .where((other) => other != currency && _nameMatchLength(label, other) > 0)
          .toList();

  // Whether [address] is an address of [currency]. Bitcoin, Litecoin and Solana addresses are
  // decoded, because their patterns overlap; other coins are checked by pattern and length.
  static bool _isAddressOf(String address, CryptoCurrency currency) {
    try {
      switch (currency) {
        case CryptoCurrency.btc:
          return BitcoinAddressUtils.validateAddress(
              address: address, network: BitcoinNetwork.mainnet);
        case CryptoCurrency.ltc:
          return BitcoinAddressUtils.validateAddress(
              address: address, network: LitecoinNetwork.mainnet);
        case CryptoCurrency.sol:
          SolAddrDecoder().decodeAddr(address);
          return true;
        default:
          return AddressValidator(type: currency).isValid(address);
      }
    } catch (_) {
      return false;
    }
  }

  // CashAddr may be written in capitals, as in QR codes. The shared cleanup then drops the colon
  // after the prefix, so put the address back in its usual lowercase form.
  static String _lowercaseCashAddr(String address) {
    final match =
        RegExp(r"^bitcoincash:?([qp][0-9a-z]{41})$", caseSensitive: false).firstMatch(address);
    if (match == null || address != address.toUpperCase()) {
      return address;
    }
    return "bitcoincash:${match.group(1)!.toLowerCase()}";
  }

  // Whether [label] names [currency] by ticker or full name, as whole words. When the label also
  // names another coin by a longer name, that one wins, so "Bitcoin Cash" doesn't name Bitcoin.
  static bool _labelNames(String label, CryptoCurrency currency) {
    final own = _nameMatchLength(label, currency);
    if (own == 0) {
      return false;
    }
    return AddressValidator.reliableValidateCurrencies
        .where((other) => other != currency)
        .every((other) => _nameMatchLength(label, other) <= own);
  }

  // The length of the longest name of [currency] (ticker or full name) that [label] holds as
  // whole words, or 0 when it holds none.
  static int _nameMatchLength(String label, CryptoCurrency currency) {
    final text = " ${_words(label)} ";
    return [currency.title, currency.fullName ?? ""]
        .map(_words)
        .where((name) => name.isNotEmpty && text.contains(" $name "))
        .fold(0, (longest, name) => name.length > longest ? name.length : longest);
  }

  static String _words(String value) =>
      value.toLowerCase().split(RegExp(r"[^a-z0-9]+")).where((w) => w.isNotEmpty).join(" ");
}
