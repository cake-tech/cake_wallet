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
  // coin its label names, such as "BTC" or "Donate Bitcoin".
  static String? _addressFromFields(List<MastodonProfileField> fields, CryptoCurrency currency) {
    final lengths = AddressValidator.getLength(currency);

    for (final field in fields) {
      if (!_labelNames(field.name, currency)) {
        continue;
      }

      final address = AddressResolverUtils.extractAddressByType(
        raw: AddressResolverUtils.stripHtmlTags(field.value),
        type: currency,
      );
      if (address == null || address.isEmpty) {
        continue;
      }
      if (lengths != null && !lengths.contains(address.length)) {
        continue;
      }

      return address;
    }

    return null;
  }

  // Whether [label] names [currency] by ticker or full name, as whole words. When the label also
  // names another coin by a longer name, that one wins, so "Bitcoin Cash" doesn't name Bitcoin.
  static bool _labelNames(String label, CryptoCurrency currency) {
    final text = " ${_words(label)} ";
    int longestMatch(CryptoCurrency c) => [c.title, c.fullName ?? ""]
        .map(_words)
        .where((name) => name.isNotEmpty && text.contains(" $name "))
        .fold(0, (longest, name) => name.length > longest ? name.length : longest);

    final own = longestMatch(currency);
    if (own == 0) {
      return false;
    }
    return AddressValidator.reliableValidateCurrencies
        .where((other) => other != currency)
        .every((other) => longestMatch(other) <= own);
  }

  static String _words(String value) =>
      value.toLowerCase().split(RegExp(r"[^a-z0-9]+")).where((w) => w.isNotEmpty).join(" ");
}
