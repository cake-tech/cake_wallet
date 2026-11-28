import "package:cw_core/crypto_currency.dart";

class AddressNetworkService {
  AddressNetworkService();

  List<CryptoCurrency> networksFor(String input) {
    return [CryptoCurrency.xmr, CryptoCurrency.btc];
  }
}
