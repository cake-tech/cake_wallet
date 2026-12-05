import "package:cake_wallet/core/address_resolver/address_resolver_service.dart";
import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/core/address_resolver/parsed_address.dart";
import "package:cake_wallet/new-ui/services/address_network_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/utils/print_verbose.dart";


class ContactLookupService {
  ContactLookupService({
    required AddressNetworkService networkService,
    required AddressResolverService resolver,
    required AppStore appStore,
  })  : _networkService = networkService,
        _resolver = resolver,
        _appStore = appStore;

  final AddressNetworkService _networkService;
  final AddressResolverService _resolver;
  final AppStore _appStore;

  List<AddressSource> get supportedSources => AddressResolverService.supportedSources;

  Future<LookupResult> lookup(String query) async {
    final input = query.trim();
    if (input.isEmpty) return LookupResult(query: input);

    final networks = _networkService.networksFor(input);
    final aliases = await _resolveAliases(input);

    return LookupResult(query: input, networks: networks, aliases: aliases);
  }

  Future<List<ParsedAddress>> _resolveAliases(String input) async {
    final wallet = _appStore.wallet;
    if (wallet == null) return const [];
    return _resolver.resolveAll(query: input, wallet: wallet);
  }
}