import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart" as sqlite;
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

final _master = Bip32Slip10Secp256k1.fromSeed(
  Uint8List.fromList(List<int>.generate(64, (i) => i + 1)),
);
final _foreignMaster = Bip32Slip10Secp256k1.fromSeed(
  Uint8List.fromList(List<int>.generate(64, (i) => i + 101)),
);
final _receiveHd = _master.derivePath("m/84'/0'/0'/0") as Bip32Slip10Secp256k1;
final _changeHd = _master.derivePath("m/84'/0'/0'/1") as Bip32Slip10Secp256k1;
final _foreignReceiveHd = _foreignMaster.derivePath("m/84'/0'/0'/0")
    as Bip32Slip10Secp256k1;
final _foreignTaprootHd = _foreignMaster.derivePath("m/86'/0'/0'/0")
    as Bip32Slip10Secp256k1;

final _ownAddress = generateP2WPKHAddress(
  hd: _receiveHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);
final _changeAddress = generateP2WPKHAddress(
  hd: _changeHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);
final _p2wpkhDeposit = generateP2WPKHAddress(
  hd: _foreignReceiveHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);
final _p2trDeposit = generateP2TRAddress(
  hd: _foreignTaprootHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);

class _FakeFrozenCoinsStore implements FrozenCoinsStore {
  @override
  Future<Set<String>> frozenIds(int walletInfoId) async => const {};

  @override
  Future<void> setFrozen(int walletInfoId, String id, bool frozen) async {}

  @override
  Future<void> deleteWallet(int walletInfoId) async {}
}

class _OfflineBitcoinWallet extends BitcoinWallet {
  _OfflineBitcoinWallet({
    required super.walletInfo,
    required List<BitcoinAddressRecord> initialAddresses,
  }) : super(
          password: "",
          derivationInfo: DerivationInfo(
            derivationType: DerivationType.bip39,
            derivationPath: "m/84'/0'/0'",
          ),
          encryptionFileUtils: encryptionFileUtilsFor(false),
          seedBytes: Uint8List.fromList(List<int>.generate(64, (i) => i + 1)),
          networkParam: BitcoinNetwork.mainnet,
          initialAddresses: initialAddresses,
          useLightning: false,
        );

  @override
  Future<void> updateAllUnspents() async {}
}

final _receiveRecord = BitcoinAddressRecord(
  _ownAddress,
  index: 0,
  type: SegwitAddresType.p2wpkh,
  network: BitcoinNetwork.mainnet,
);
final _changeRecord = BitcoinAddressRecord(
  _changeAddress,
  index: 0,
  isHidden: true,
  type: SegwitAddresType.p2wpkh,
  network: BitcoinNetwork.mainnet,
);

_OfflineBitcoinWallet _wallet({int inputValue = 100000}) {
  final wallet = _OfflineBitcoinWallet(
    walletInfo: WalletInfo.external(
      id: "send_all_exact_build_test",
      name: "send_all_exact_build_test",
      type: WalletType.bitcoin,
      isRecovery: false,
      restoreHeight: 0,
      date: DateTime(2026),
      dirPath: "",
      path: "",
      address: _ownAddress,
    ),
    initialAddresses: [_receiveRecord, _changeRecord],
  );
  wallet
    ..unspentCoins = [
      BitcoinUnspent(_receiveRecord, List.filled(64, "a").join(), inputValue, 0),
    ]
    ..currentChainTip = 800000;
  return wallet;
}

BitcoinTransactionCredentials _credentials(String address, Money amount, {int feeRate = 10}) =>
    BitcoinTransactionCredentials(
      [
        OutputInfo(
          address: address,
          sendAll: false,
          isParsedAddress: false,
          cryptoAmount: amount,
        ),
      ],
      priority: BitcoinTransactionPriority.custom,
      feeRate: feeRate,
      coinTypeToSpendFrom: UnspentCoinType.nonMweb,
    );

Future<({Money estimate, Money fee, Money margin, Money safeMax})> _a52Max(
  _OfflineBitcoinWallet wallet,
  int quoteFeeRate, {
  int inputValue = 100000,
}) async {
  final balance = Money.fromInt(inputValue, CryptoCurrency.btc);
  final estimate = await wallet.estimateSendAllAmount(
    priority: BitcoinTransactionPriority.custom,
    customFeeRate: quoteFeeRate,
  );
  final fee = balance - estimate;
  final margin = Money(
    fee.amount * BigInt.from(20) ~/ BigInt.from(100),
    CryptoCurrency.btc,
  );
  return (estimate: estimate, fee: fee, margin: margin, safeMax: estimate - margin);
}

void main() {
  late FrozenCoinsStore originalFrozenStore;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    final database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute(
      "CREATE TABLE walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
    sqlite.db = database;
  });

  tearDownAll(() async {
    await sqlite.db?.close();
    sqlite.db = null;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    originalFrozenStore = FrozenCoinsStore.instance;
    FrozenCoinsStore.instance = _FakeFrozenCoinsStore();
  });

  tearDown(() => FrozenCoinsStore.instance = originalFrozenStore);

  test("margin builds for a P2WPKH deposit address", () async {
    final wallet = _wallet();
    final quote = await _a52Max(wallet, 10);
    final pending = await wallet.createTransaction(
      _credentials(_p2wpkhDeposit, quote.safeMax, feeRate: 10),
    ) as PendingBitcoinTransaction;

    expect(pending.amount, quote.safeMax);
    expect(pending.outputs, hasLength(1));
    expect(pending.outputs.single.amount, quote.safeMax.amount);
  });

  test("margin builds for a P2TR deposit address", () async {
    final wallet = _wallet();
    final quote = await _a52Max(wallet, 10);
    final pending = await wallet.createTransaction(
      _credentials(_p2trDeposit, quote.safeMax, feeRate: 10),
    ) as PendingBitcoinTransaction;

    expect(pending.amount, quote.safeMax);
    expect(pending.outputs, hasLength(1));
    expect(pending.outputs.single.amount, quote.safeMax.amount);
  });

  test("margin builds for a P2TR deposit address with a 10% fee-rate rise", () async {
    final wallet = _wallet();
    final quote = await _a52Max(wallet, 10);
    final pending = await wallet.createTransaction(
      _credentials(_p2trDeposit, quote.safeMax, feeRate: 11),
    ) as PendingBitcoinTransaction;

    expect(pending.amount, quote.safeMax);
    expect(pending.outputs, hasLength(1));
    expect(pending.outputs.single.amount, quote.safeMax.amount);
  });
}
