import 'package:cake_wallet/core/address_resolver/address_lookup_provider.dart';
import 'package:cake_wallet/core/address_resolver/address_sources.dart';
import 'package:cake_wallet/core/address_resolver/bip_353/bip_353_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/ens/ens_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/fio/fio_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/lnurl_pay/lnurl_pay_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/mastodon/mastodon_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/nostr/nostr_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/openalias/openalias_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/parsed_address.dart';
import 'package:cake_wallet/core/address_resolver/thorchain/thorchain_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/twitter/twitter_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/unstoppable/unstoppable_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/wellknown/wellknown_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/yat/yat_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/zano/zano_alias_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/zcash/zcash_address_provider.dart';
import 'package:cake_wallet/core/address_resolver/zcash/zcash_me_address_provider.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_base.dart';

class AddressResolverService {
  AddressResolverService({required this.settingsStore});

  final SettingsStore settingsStore;

  static const _providerTimeout = Duration(seconds: 10);

  static const supportedSources = [
    AddressSource.lnurlPay,
    AddressSource.twitter,
    AddressSource.mastodon,
    AddressSource.yatRecord,
    AddressSource.unstoppableDomains,
    AddressSource.openAlias,
    AddressSource.ens,
    AddressSource.zcashName,
    AddressSource.zcashAddress,
    AddressSource.wellKnown,
    AddressSource.zanoAlias,
    AddressSource.bip353,
    AddressSource.fio,
    AddressSource.thorChain,
    AddressSource.nostr,
  ];

  List<AddressLookupProvider> _buildProviders() {
    final allProviders = <AddressLookupProvider>[
      LNUrlPayAddressProvider(),
      TwitterAddressProvider(),
      MastodonAddressProvider(),
      YatAddressProvider(),
      UnstoppableAddressProvider(),
      OpenaliasAddressProvider(),
      EnsAddressProvider(),
      ZcashNameAddressProvider(),
      ZcashMeAddressProvider(),
      WellKnownAddressProvider(),
      ZanoAliasAddressProvider(),
      Bip353AddressProvider(),
      FioAddressProvider(),
      ThorchainAddressProvider(),
      NostrAddressProvider(),
    ];

    return allProviders.where((provider) => supportedSources.contains(provider.source)).toList();
  }

  List<AddressLookupProvider> _providersFor(String query) {
    final providers = <AddressLookupProvider>[];

    for (final provider in _buildProviders()) {
      final src = provider.source.label;
      if (!provider.isEnabled(settingsStore)) {
        printV("[address resolver service] ...skipping $src (disabled)");
        continue;
      }
      if (!provider.canHandle(query)) {
        printV("[address resolver service] ...skipping $src (cannot handle)");
        continue;
      }
      providers.add(provider);
    }

    return providers;
  }

  Future<List<ParsedAddress>> resolve({
    required String query,
    required WalletBase wallet,
    required CryptoCurrency currency,
  }) async {
    final cur = currency.title;

    for (final provider in _providersFor(query)) {
      final src = provider.source.label;

      if (!provider.supportedCurrencies.contains(currency)) {
        printV("[address resolver service] ...skipping $src (unsupported currency $cur)");
        continue;
      }

      try {
        printV("[address resolver service] ...resolving $src - $cur - $query");
        final results = await provider
            .resolve(query: query, currencies: [currency], wallet: wallet)
            .timeout(_providerTimeout);

        if (results.isNotEmpty) {
          final parsedAddress = results.first.parsedAddressByCurrencyMap[currency];
          final parsedAddressStr = parsedAddress == null || parsedAddress.isEmpty
              ? "N/A"
              : parsedAddress;
          printV("[address resolver service] resolved $src - $cur - $parsedAddressStr");
          return [results.first];
        }
      } catch (e) {
        printV("[address resolver service] Error resolving $src: $e");
      }
    }

    return [];
  }

  Future<List<ParsedAddress>> resolveAll({
    required String query,
    required WalletBase wallet,
  }) async {
    final providers = _providersFor(query);

    printV(
      '[address resolver service] resolveAll "$query" with '
      '${providers.map((p) => p.source.label).join(", ")}',
    );

    final results = await Future.wait(
      providers.map((provider) async {
        final src = provider.source.label;
        try {
          final resolved = await provider
              .resolve(query: query, currencies: provider.supportedCurrencies, wallet: wallet)
              .timeout(_providerTimeout);
          printV("[address resolver service] $src resolved ${resolved.length} result(s)");
          return resolved;
        } catch (e) {
          printV("[address resolver service] Error resolving $src: $e");
          return <ParsedAddress>[];
        }
      }),
    );

    return results
        .expand((items) => items)
        .where((a) => a.parsedAddressByCurrencyMap.values.any((v) => v.isNotEmpty))
        .toList();
  }
}
