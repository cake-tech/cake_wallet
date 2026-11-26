import "package:cw_core/external_currency.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

ExternalCurrency _external(String tag, String title) =>
    ExternalCurrency(id: 1, assetKey: "$tag/symbol:$title", title: title, tag: tag);

void main() {
  test("external currencies get the wallet type of their network tag", () {
    expect(cryptoCurrencyOrTokenToWalletType(_external("ETH", "PEPE")), WalletType.ethereum);
    expect(cryptoCurrencyOrTokenToWalletType(_external("BSC", "CAKE")), WalletType.bsc);
    expect(cryptoCurrencyOrTokenToWalletType(_external("POL", "QUICK")), WalletType.polygon);
    expect(cryptoCurrencyOrTokenToWalletType(_external("ARB", "GMX")), WalletType.arbitrum);
    expect(cryptoCurrencyOrTokenToWalletType(_external("ROB", "TSLA")), WalletType.robinhood);
    expect(cryptoCurrencyOrTokenToWalletType(_external("SOL", "BONK")), WalletType.solana);
    expect(cryptoCurrencyOrTokenToWalletType(_external("TRX", "USDD")), WalletType.tron);
  });

  test("external currencies on chains Cake has no wallet for have no wallet type", () {
    expect(cryptoCurrencyOrTokenToWalletType(_external("TON", "USDT")), isNull);
    expect(cryptoCurrencyOrTokenToWalletType(_external("OP", "USDC")), isNull);
    expect(cryptoCurrencyOrTokenToWalletType(_external("WORLDCHAIN", "WLD")), isNull);
  });

  test("an unknown tag keeps resolving to no wallet type", () {
    for (var i = 0; i < 3; i++) {
      expect(cryptoCurrencyOrTokenToWalletType(_external("LENS", "T$i")), isNull);
    }
  });
}
