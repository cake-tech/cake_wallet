import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/core/address_resolver/parsed_address.dart";
import "package:cw_core/crypto_currency.dart";

class LookupOption {
  const LookupOption({
    required this.label,
    this.secondaryLabel,
    this.iconPath,
    this.currencies = const [],
  });

  final String label;
  final String? secondaryLabel;
  final String? iconPath;
  final List<CryptoCurrency> currencies;
}

class LookupResult {
  const LookupResult({required this.query, this.networks = const [], this.aliases = const []});

  final String query;
  final List<CryptoCurrency> networks;
  final List<ParsedAddress> aliases;

  bool get isEmpty => networks.isEmpty && aliases.isEmpty;

  List<LookupOption> get networkOptions => [
    for (final currency in networks)
      LookupOption(
        label: currency.fullName ?? currency.title,
        secondaryLabel: currency.tag,
        iconPath: currency.iconPath,
      ),
  ];

  List<LookupOption> get aliasOptions => [
    for (final alias in aliases)
      LookupOption(
        label: alias.addressSource.label,
        iconPath: alias.addressSource.iconPath,
        currencies: [
          for (final entry in alias.parsedAddressByCurrencyMap.entries)
            if (entry.value.isNotEmpty) entry.key,
        ],
      ),
  ];

  int get optionCount => networks.length + aliases.length;

  LookupSelection selectionAt(int index) => index < networks.length
      ? RawAddressSelection(address: query, currency: networks[index])
      : AliasSelection(query: query, alias: aliases[index - networks.length]);
}

sealed class LookupSelection {
  const LookupSelection();
}

final class RawAddressSelection extends LookupSelection {
  const RawAddressSelection({required this.address, required this.currency});

  final String address;
  final CryptoCurrency currency;
}

final class AliasSelection extends LookupSelection {
  const AliasSelection({required this.query, required this.alias});

  final String query;
  final ParsedAddress alias;

  AddressSource get source => alias.addressSource;
  String get handle => alias.handle.isNotEmpty ? alias.handle : query;

  Map<CryptoCurrency, String> get addresses => {
    for (final entry in alias.parsedAddressByCurrencyMap.entries)
      if (entry.value.isNotEmpty) entry.key: entry.value,
  };

  String? get suggestedName => alias.profileName.isEmpty ? null : alias.profileName;

  String? get suggestedImageUrl => alias.profileImageUrl.isEmpty ? null : alias.profileImageUrl;
}
