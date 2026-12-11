import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/electrum_account.dart";
import "package:cw_bitcoin/electrum_wallet_addresses.dart";
import "package:cw_bitcoin/litecoin_wallet_addresses.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

final _master = Bip32Slip10Secp256k1.fromSeed(List<int>.generate(64, (i) => i));

Bip32Slip10Secp256k1 _derive(String path) => _master.derivePath(path) as Bip32Slip10Secp256k1;

final _accountHd = _derive("m/84'/2'/0'");

const _mwebChange = "mweb_change";

WalletInfo _walletInfo({BitcoinAddressType? addressPageType}) => WalletInfo.external(
      id: "litecoin_mweb_change_test",
      name: "litecoin_mweb_change_test",
      type: WalletType.litecoin,
      isRecovery: false,
      restoreHeight: 0,
      date: DateTime(2026),
      dirPath: "",
      path: "",
      address: "",
    )..addressPageType = addressPageType?.toString();

ElectrumAccounts _accounts() => ElectrumAccounts(
  primaryTypes: LITECOIN_ADDRESS_TYPES,
  currency: CryptoCurrency.ltc,
  accountHd: _accountHd,
  masterHd: _master,
  coinType: 2,
)..getOrCreate(0);

LitecoinWalletAddresses _addresses(
  ElectrumAccounts accounts, {
  bool mwebEnabled = false,
  BitcoinAddressType? addressPageType,
  List<BitcoinAddressRecord> initialAddresses = const [],
}) {
  final addresses = LitecoinWalletAddresses(
    _walletInfo(addressPageType: addressPageType),
    accounts: accounts,
    network: LitecoinNetwork.mainnet,
    isHardwareWallet: false,
    mwebHd: null,
    mwebEnabled: mwebEnabled,
    scanSecretOverride: null,
    spendPubkeyOverride: null,
    initialAddresses: initialAddresses,
  );
  addresses.mwebAddrs
    ..clear()
    ..add(_mwebChange)
    ..addAll([for (var i = 0; i < 30; i++) "mweb_receive_$i"]);
  return addresses;
}

BitcoinAddressRecord _regularChange(ElectrumAccounts accounts, int index) => BitcoinAddressRecord(
      generateP2WPKHAddress(
        hd: accounts.hdFor(accountIndex: 0, type: SegwitAddresType.p2wpkh, isChange: true)!,
        network: LitecoinNetwork.mainnet,
        index: index,
      ),
      index: index,
      isHidden: true,
      type: SegwitAddresType.p2wpkh,
      network: LitecoinNetwork.mainnet,
    );

BitcoinAddressRecord _savedMwebChange() => BitcoinAddressRecord(
      _mwebChange,
      index: 0,
      isHidden: true,
      type: SegwitAddresType.mweb,
      network: null,
    );

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute("CREATE TABLE walletInfoAddress "
        "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
        "address TEXT)");
  });

  test("standard MWEB change key does not map to the MWEB change address", () {
    final accounts = _accounts();
    final addresses = _addresses(accounts);
    final changeHd = accounts.hdFor(
      accountIndex: 0,
      type: SegwitAddresType.mweb,
      isChange: true,
    )!;

    final address = addresses.getAddress(
      index: 0,
      hd: changeHd,
      addressType: SegwitAddresType.mweb,
    );

    expect(address, "mweb_receive_0");
  });

  test("legacy change key maps to the MWEB change address", () {
    final accounts = _accounts();
    final addresses = _addresses(accounts);
    final legacyChangeHd = accounts.hdFor(
      accountIndex: 0,
      type: SegwitAddresType.mweb,
      isChange: true,
      isLegacy: true,
    )!;

    final address = addresses.getAddress(
      index: 0,
      hd: legacyChangeHd,
      addressType: SegwitAddresType.mweb,
    );

    expect(address, _mwebChange);
  });

  for (final mwebEnabled in [false, true]) {
    test("regular change skips a saved MWEB change record (MWEB ${mwebEnabled ? "on" : "off"})",
        () async {
      final accounts = _accounts();
      final addresses = _addresses(
        accounts,
        mwebEnabled: mwebEnabled,
        initialAddresses: [
          _regularChange(accounts, 0),
          _savedMwebChange(),
          _regularChange(accounts, 1),
        ],
      );

      final picked = <String>{};
      for (var i = 0; i < 6; i++) {
        final change =
            await addresses.getChangeAddress(coinTypeToSpendFrom: UnspentCoinType.nonMweb);
        picked.add(change.address);
      }

      expect(picked, {_regularChange(accounts, 0).address, _regularChange(accounts, 1).address});
    });
  }

  test("MWEB receive page with no regular change left creates a regular change address",
      () async {
    final accounts = _accounts();
    final addresses = _addresses(
      accounts,
      addressPageType: SegwitAddresType.mweb,
      initialAddresses: [_savedMwebChange()],
    );

    final change = await addresses.getChangeAddress(coinTypeToSpendFrom: UnspentCoinType.nonMweb);

    expect(addresses.addressPageType, SegwitAddresType.mweb);
    expect(change.type, SegwitAddresType.p2wpkh);
    expect(change.address, _regularChange(accounts, 0).address);
  });
}
