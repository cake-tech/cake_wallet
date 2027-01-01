import "dart:io";

import "package:cake_wallet/reactions/wallet_utils.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  for (final type in WalletType.values.where(hasTokens)) {
    test("$type has the badge that marks its tokens", () {
      final path = walletTypeToCryptoCurrency(type).chainIconPath;

      expect(path, startsWith("assets/new-ui/chain_badges/"));
      // compile_graphics.sh makes the picture of the app from this one
      expect(File(path!.replaceFirst("assets/new-ui", "res/pictures")).existsSync(), isTrue);
    });
  }
}
