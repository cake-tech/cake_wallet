import "dart:convert";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:flutter_test/flutter_test.dart";

BitcoinAddressRecord _stored(String address) => BitcoinAddressRecord.fromJSON(
      json.encode({
        "address": address,
        "index": 3,
        "isHidden": true,
        "isHiddenChecked": true,
        "isUsed": true,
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

  for (final String address in [legacyFormat, cashAddress]) {
    test("opening a wallet keeps what its file holds for $address", () {
      final BitcoinAddressRecord record = BitcoinCashWalletBase.cashAddressRecord(_stored(address));

      expect(record.address, cashAddress);
      expect(record.index, 3);
      expect(record.isHidden, isTrue);
      expect(record.isHiddenChecked, isTrue);
      expect(record.isUsed, isTrue);
      expect(record.txCount, 2);
      expect(record.balance, 1500);
      expect(record.name, "Rent");
      expect(record.type, P2pkhAddressType.p2pkh);
    });
  }
}
