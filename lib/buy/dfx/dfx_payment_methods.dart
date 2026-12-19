List<String> dfxSellPaymentMethods(Map<String, dynamic> fiat, Map<String, dynamic> asset) {
  if (asset["sellable"] != true) {
    return [];
  }

  bool isEnabled(String flag) => fiat[flag] == true && asset[flag] == true;

  return [
    "Bank",
    if (isEnabled("cardSellable")) "Card",
    if (isEnabled("instantSellable")) "Instant",
  ];
}
