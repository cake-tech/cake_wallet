import "package:cake_wallet/generated/i18n.dart";

enum FiatValueMode {
  historical,
  current;

  String get title {
    switch (this) {
      case FiatValueMode.historical:
        return S.current.fiat_value_historical;
      case FiatValueMode.current:
        return S.current.fiat_value_current;
    }
  }
}
