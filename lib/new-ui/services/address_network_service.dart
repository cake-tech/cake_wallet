import "package:cake_wallet/core/address_validator.dart";
import "package:cw_core/crypto_currency.dart";

class AddressNetworkService {
  AddressNetworkService();

  static final List<CryptoCurrency> _candidates = AddressValidator.reliableValidateCurrencies
      .where((c) => c != CryptoCurrency.sol && c != CryptoCurrency.btcln)
      .toList();


  static final List<CryptoCurrency> _evmNetworks = [
    CryptoCurrency.eth,
    CryptoCurrency.maticpoly,
    CryptoCurrency.baseEth,
    CryptoCurrency.arbEth,
    CryptoCurrency.bnb,
  ];

  static final _solanaAddress = RegExp(r"^[1-9A-HJ-NP-Za-km-z]{32,44}$");
  static final _bolt11Invoice = RegExp(AddressValidator.bolt11InvoiceMatcher, caseSensitive: false);
  static final _lnurl = RegExp(AddressValidator.lnurlMatcher, caseSensitive: false);
  static final _whitespace = RegExp(r"\s");


  static final Map<CryptoCurrency, bool Function(String)> _extraChecks = {
    CryptoCurrency.trx: (a) => a.startsWith("T"),
    CryptoCurrency.xrp: (a) => a.startsWith("r") || a.startsWith("X"),
  };

  final Map<CryptoCurrency, AddressValidator> _validators = {};

  List<CryptoCurrency> networksFor(String input) {
    final address = input.trim();

    if (address.isEmpty || address.contains("@") || _whitespace.hasMatch(address)) {
      return const [];
    }

    if (_bolt11Invoice.hasMatch(address)) return const [];
    if (_lnurl.hasMatch(address)) return [CryptoCurrency.btcln];

    if (_isValid(CryptoCurrency.eth, address)) return List.of(_evmNetworks);

    final networks = [
      for (final currency in _candidates)
        if (_isValid(currency, address)) currency,
    ];

    if (networks.isEmpty && _solanaAddress.hasMatch(address)) {
      networks.add(CryptoCurrency.sol);
    }

    return networks;
  }

  bool _isValid(CryptoCurrency currency, String address) {
    final validator = _validators.putIfAbsent(currency, () => AddressValidator(type: currency));

    final pattern = validator.pattern;
    if (pattern == null || pattern.isEmpty) return false;

    if (!validator.isValid(address)) return false;
    return _extraChecks[currency]?.call(address) ?? true;
  }
}
