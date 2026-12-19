import "dart:convert";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:flutter_test/flutter_test.dart";

BitcoinAddressRecord _stored(String address, Map<String, bool> flags) =>
    BitcoinAddressRecord.fromJSON(
      json.encode({
        "address": address,
        "index": 3,
        ...flags,
        "txCount": 2,
        "balance": 1500,
        "name": "Rent",
        "type": P2pkhAddressType.p2pkh.toString(),
      }),
      network: BitcoinCashNetwork.mainnet,
    );

void main() {
  const String legacyFormat = "1BpEi6DfDAUFd7GtittLSdBeYJvcoaVggu";
  const String cashAddress = "bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a";

  // Two sets so that swapping any two of the flags shows up in one of them
  const flagSets = [
    {"isHidden": true, "isHiddenChecked": false, "isHandedOut": true, "isUsed": false},
    {"isHidden": true, "isHiddenChecked": true, "isHandedOut": false, "isUsed": false},
  ];

  for (final String address in [legacyFormat, cashAddress]) {
    for (final flags in flagSets) {
      test("opening a wallet keeps what its file holds for $address, $flags", () {
        final BitcoinAddressRecord record =
            BitcoinCashWalletBase.cashAddressRecord(_stored(address, flags));

        expect(record.address, cashAddress);
        expect(record.index, 3);
        expect(record.isHidden, flags["isHidden"]);
        expect(record.isHiddenChecked, flags["isHiddenChecked"]);
        expect(record.isHandedOut, flags["isHandedOut"]);
        expect(record.isUsed, flags["isUsed"]);
        expect(record.txCount, 2);
        expect(record.balance, 1500);
        expect(record.name, "Rent");
        expect(record.type, P2pkhAddressType.p2pkh);
      });
    }
  }
}
