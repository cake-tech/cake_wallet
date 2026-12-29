import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_wallet_addresses.dart";
import "package:cw_bitcoin/litecoin_wallet_addresses.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "helpers/fakes.dart";
import "helpers/fixtures.dart";

final _receive = testP2wpkhAddresses("m/84'/0'/0'/0", 5);
final _change = testP2wpkhAddresses("m/84'/0'/0'/1", 3);
final _ltcReceive =
    testP2wpkhAddresses("m/84'/2'/0'/0", 5, network: LitecoinNetwork.mainnet);
const _mweb = "ltcmweb1-placeholder";

ElectrumAccounts _litecoinAccounts() => ElectrumAccounts(
      primaryTypes: LITECOIN_ADDRESS_TYPES,
      currency: CryptoCurrency.ltc,
      accountHd: testHd("m/84'/2'/0'"),
      masterHd: testMaster,
      coinType: 2,
    )..getOrCreate(0);

class _LitecoinAddresses extends LitecoinWalletAddresses {
  _LitecoinAddresses(super.walletInfo)
      : super(
          accounts: _litecoinAccounts(),
          network: LitecoinNetwork.mainnet,
          isHardwareWallet: false,
          mwebHd: null,
          mwebEnabled: true,
          scanSecretOverride: null,
          spendPubkeyOverride: null,
          initialAddresses: [
            ...testRecords(_ltcReceive, network: LitecoinNetwork.mainnet),
            BitcoinAddressRecord(
              _mweb,
              index: 0,
              type: SegwitAddresType.mweb,
              network: LitecoinNetwork.mainnet,
            ),
          ],
        );

  @override
  Future<void> saveAddressesInBox() async {}
}

Future<T> _ready<T extends ElectrumWalletAddresses>(T addresses) async {
  // Lets the constructor's un-awaited used/hidden/manual loads land before the test edits them.
  await addresses.walletInfo.getManualAddresses();
  return addresses;
}

Future<TestBitcoinAddresses> _bitcoin({BitcoinAddressType? addressPageType}) =>
    _ready(TestBitcoinAddresses(
      testWalletInfo("picker_test", addressPageType: addressPageType),
      masterHd: testMaster,
      records: [...testRecords(_receive), ...testRecords(_change, isHidden: true)],
    ));

Future<_LitecoinAddresses> _litecoin({BitcoinAddressType? addressPageType}) =>
    _ready(_LitecoinAddresses(testWalletInfo(
        "picker_test",
        type: WalletType.litecoin,
        addressPageType: addressPageType,
      )));

void main() {
  setUpAll(openTestDatabase);

  test("addressForBuy skips hidden addresses", () async {
    final addresses = await _bitcoin();
    expect(addresses.addressForBuy, _receive[0]);

    addresses.hiddenAddresses.add(_receive[0]);

    expect(addresses.addressForBuy, _receive[1]);
  });

  test("on the Silent Payments page, the SegWit address is active", () async {
    final addresses = await _bitcoin(addressPageType: SilentPaymentsAddresType.p2sp);
    addresses.hiddenAddresses.add(_receive[0]);

    await addresses.updateAddressesInBox();

    expect(addresses.address, addresses.silentAddress.toString());
    expect(addresses.addressesMap[_receive[1]], "Active");
    expect(addresses.addressesMap[addresses.silentAddress.toString()], "Silent Payments");
    expect(addresses.addressesMap.containsKey(_receive[0]), isFalse);
  });

  test("on the MWEB page, the MWEB address is active but buy uses a regular address", () async {
    final addresses = await _litecoin(addressPageType: SegwitAddresType.mweb);
    addresses.hiddenAddresses.add(_ltcReceive[0]);

    await addresses.updateAddressesInBox();

    expect(addresses.address, _mweb);
    expect(addresses.addressesMap[_mweb], "Active - MWEB");
    expect(
        addresses.addressesMap.values.where((label) => label.startsWith("Active")), hasLength(1));
    expect(addresses.addressForBuy, _ltcReceive[1]);
  });

  test("on the Litecoin SegWit page, its own address stays active", () async {
    final addresses = await _litecoin();

    await addresses.updateAddressesInBox();

    expect(addresses.addressForBuy, addresses.address);
    expect(addresses.addressesMap[_ltcReceive[0]], "Active");
    expect(addresses.addressesMap[_mweb], "MWEB");
  });
}
