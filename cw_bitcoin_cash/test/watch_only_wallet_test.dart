import "dart:convert";
import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_bitcoin/psbt/v0_deserialize.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:ledger_bitcoin/psbt.dart";
import "package:mobx/mobx.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";
import "package:ur/cbor_lite.dart";
import "package:ur/ur.dart";
import "package:ur/ur_encoder.dart";

// The account m/44'/145'/0' of the seed "abandon abandon ... about"
const _xpub = "xpub6ByHsPNSQXTWZ7PLESMY2FufyYWtLXagSUpMQq7Un96SiThZH2iJB1X7"
    "pwviH1WtKVeDP6K8d6xxFzzoaFzF3s8BKCZx8oEDdDkNnp4owAZ";

const _receivePrevious =
    "0200000001010101010101010101010101010101010101010101010101010101010101010100000000020100ffffff"
    "ff02d20400000000000017a91407070707070707070707070707070707070707078760ea0000000000001976a91408"
    "6a977c7dad32a56996af2ce90a727238d4899888ac00000000";
const _changePrevious =
    "0200000001020202020202020202020202020202020202020202020202020202020202020201000000020101ffffff"
    "ff01c8af0000000000001976a914ed8539f4ace957235abdf9c3c102be7ef74078cd88ac00000000";

/// A payment signed with libauth, once as a PSBT like a signing device gives it back and once as
/// the transaction.
const _signedPsbt =
    "70736274ff0100fdfe0002000000027e1f03e661bea5a69945a3d97b99088d96453cae5e3439069d1927dc74360f70"
    "0100000000feffffffcb56a358e4bbae6733388a9f6f2613694284fc0eb7d924bd905d83d1835c0c710000000000fe"
    "ffffff0550c30000000000001976a914111111111111111111111111111111111111111188ac204e00000000000017"
    "a914222222222222222222222222222222222222222287102700000000000023aa2033333333333333333333333333"
    "33333333333333333333333333333333333333870000000000000000096a0763757063616b65505f00000000000019"
    "76a9140f7ccfb41439964c42e9fb881c88afd8df38ad2c88acb9120600000100770200000001010101010101010101"
    "010101010101010101010101010101010101010101010100000000020100ffffffff02d20400000000000017a91407"
    "070707070707070707070707070707070707078760ea0000000000001976a914086a977c7dad32a56996af2ce90a72"
    "7238d4899888ac0000000001076a47304402203967f0437bae2e7a0ce38c11bca7ebeb24bafb4c5d8db0c16ce6d4e4"
    "49dc6cf40220424ca9138613856f5342b004e732d5da8d63155cb647ed8a308e3c98dd524fa2412102bbe7dbcdf8b2"
    "261530a867df7180b17a90b482f74f2736b8a30d3f756e42e217000100570200000001020202020202020202020202"
    "020202020202020202020202020202020202020201000000020101ffffffff01c8af0000000000001976a914ed8539"
    "f4ace957235abdf9c3c102be7ef74078cd88ac0000000001076a47304402204dfd328787381f38d1182446c9e6b17b"
    "0c813c34827e044c914f76a1ab9ddd0e02201a5a47e3df61d11923ff4a3aaf29b663f7a4e3788ca10bf3157bd46a47"
    "d37514412103f21ac096d8f3e464ddcb5aac977acdf4ca168ebcdbfe8379b1c443d1b9e5093700000000002202032f"
    "d264d3ae1bde35f8e7e92b2eefa72e5acdb70d42a1756944587e68a1b606e118000000002c00008091000080000000"
    "80010000000700000000";
const _signedTransaction =
    "02000000027e1f03e661bea5a69945a3d97b99088d96453cae5e3439069d1927dc74360f70010000006a4730440220"
    "3967f0437bae2e7a0ce38c11bca7ebeb24bafb4c5d8db0c16ce6d4e449dc6cf40220424ca9138613856f5342b004e7"
    "32d5da8d63155cb647ed8a308e3c98dd524fa2412102bbe7dbcdf8b2261530a867df7180b17a90b482f74f2736b8a3"
    "0d3f756e42e217feffffffcb56a358e4bbae6733388a9f6f2613694284fc0eb7d924bd905d83d1835c0c7100000000"
    "6a47304402204dfd328787381f38d1182446c9e6b17b0c813c34827e044c914f76a1ab9ddd0e02201a5a47e3df61d1"
    "1923ff4a3aaf29b663f7a4e3788ca10bf3157bd46a47d37514412103f21ac096d8f3e464ddcb5aac977acdf4ca168e"
    "bcdbfe8379b1c443d1b9e50937feffffff0550c30000000000001976a9141111111111111111111111111111111111"
    "11111188ac204e00000000000017a914222222222222222222222222222222222222222287102700000000000023aa"
    "203333333333333333333333333333333333333333333333333333333333333333870000000000000000096a076375"
    "7063616b65505f0000000000001976a9140f7ccfb41439964c42e9fb881c88afd8df38ad2c88acb9120600";

String _hex(List<int> bytes) => BytesUtils.toHexString(bytes);

String _txId(String rawTx) =>
    _hex(QuickCrypto.sha256DoubleHash(BytesUtils.fromHexString(rawTx)).reversed.toList());

class _FakeClient extends ElectrumClient {
  _FakeClient({required this.changeScriptHash});

  final String changeScriptHash;
  final Map<String, String> transactions = {
    for (final rawTx in [_receivePrevious, _changePrevious]) _txId(rawTx): rawTx,
  };
  final List<String> sent = [];
  bool isOnline = false;

  @override
  bool get isConnected => isOnline;

  // After the payment only its change is left
  @override
  Future<List<Map<String, dynamic>>?> getListUnspent(String scriptHash) async => isOnline
      ? [
          if (scriptHash == changeScriptHash)
            {"tx_hash": _txId(_signedTransaction), "tx_pos": 4, "value": 24400, "height": 0},
        ]
      : null;

  @override
  Future<Map<String, dynamic>> getBalance(String scriptHash, {bool throwOnError = false}) async =>
      {"confirmed": 0, "unconfirmed": scriptHash == changeScriptHash ? 24400 : 0};

  // An empty answer is what the client gives when the server does not
  @override
  Future<String> getTransactionHex({required String hash}) async => transactions[hash] ?? "";

  @override
  Future<String> broadcastTransaction({
    required String transactionRaw,
    BasedUtxoNetwork? network,
    void Function(int)? idCallback,
  }) async {
    sent.add(transactionRaw);
    return _txId(transactionRaw);
  }
}

void main() {
  late BitcoinCashWallet wallet;
  late _FakeClient client;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
    await db!.execute(
      "CREATE TABLE FrozenCoin (walletInfoId INTEGER, id TEXT, frozen INTEGER)",
    );
  });

  tearDownAll(() => db?.close());

  setUp(() {
    final account = Bip32Slip10Secp256k1.fromExtendedKey(_xpub);
    BitcoinAddressRecord record(int index, {required bool isHidden}) => BitcoinAddressRecord(
          ECPublic.fromBip32(account.derivePath("${isHidden ? 1 : 0}/$index").publicKey)
              .toP2pkhAddress()
              .toAddress(BitcoinCashNetwork.mainnet),
          index: index,
          isHidden: isHidden,
          type: P2pkhAddressType.p2pkh,
          network: BitcoinCashNetwork.mainnet,
        );
    final receive = record(0, isHidden: false);
    final change = record(3, isHidden: true);

    client = _FakeClient(changeScriptHash: change.getScriptHash(BitcoinCashNetwork.mainnet));
    wallet = BitcoinCashWallet(
      xpub: _xpub,
      password: "",
      walletInfo: WalletInfo.external(
        id: "bitcoinCash_watch_only",
        name: "watch_only",
        type: WalletType.bitcoinCash,
        isRecovery: true,
        restoreHeight: 0,
        date: DateTime(2026),
        dirPath: "",
        path: "",
        address: "",
      ),
      derivationInfo: DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: "m/44'/145'/0'",
      ),
      encryptionFileUtils: encryptionFileUtilsFor(false),
      initialAddresses: [receive, change],
      addressPageType: P2pkhAddressType.p2pkh,
    )
      ..electrumClient = client
      ..unspentCoins = [
        BitcoinUnspent(receive, _txId(_receivePrevious), 60000, 1),
        BitcoinUnspent(change, _txId(_changePrevious), 45000, 0),
      ];
  });

  Future<PendingBitcoinTransaction> pay() async => await wallet.createTransaction(
        BitcoinTransactionCredentials(
          [
            OutputInfo(
              address: "bitcoincash:qqg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3zye3kwllue",
              sendAll: false,
              isParsedAddress: false,
              cryptoAmount: Money.fromInt(90000, CryptoCurrency.bch),
              memo: "cupcake",
            ),
          ],
          priority: null,
          feeRate: 1,
        ),
      ) as PendingBitcoinTransaction;

  test("a payment is a request for the device that holds the keys", () async {
    final tx = await pay();
    expect(tx.shouldCommitUR(), isTrue);

    final psbt = PsbtV2()..deserializeV0(tx.unsignedPsbt!);
    expect(psbt.getGlobalInputCount(), 2);
    expect(
      {for (var i = 0; i < 2; i++) _hex(psbt.getInputNonWitnessUtxo(i)!)},
      {_receivePrevious, _changePrevious},
    );
    expect([for (var i = 0; i < 2; i++) psbt.getInputSighashType(i)], [0x41, 0x41]);

    final outputs = {
      for (var i = 0; i < psbt.getGlobalOutputCount(); i++)
        _hex(psbt.getOutputScript(i)): psbt.getOutputAmount(i),
    };
    expect(outputs, hasLength(3));
    expect(outputs["76a914${"11" * 20}88ac"], 90000);
    expect(outputs["6a0763757063616b65"], 0);
    expect(
      outputs.values.fold<int>(0, (sum, value) => sum + value) + tx.fee.amount.toInt(),
      60000 + 45000,
    );

    // Only Cupcake signs for Bitcoin Cash
    expect((await tx.commitUR()).keys, ["Cupcake bcur"]);
  });

  test("a payment fails when the server does not send a previous transaction", () async {
    client.transactions.remove(_txId(_changePrevious));
    await expectLater(pay(), throwsA(isA<ServerResponseException>()));
  });

  test("the signed payment is sent byte for byte", () async {
    final cbor = CBOREncoder()
      ..encodeBytes(Uint8List.fromList(BytesUtils.fromHexString(_signedPsbt)));
    final encoder = UREncoder(UR("psbt", cbor.getBytes()), 120);
    final frames = <String>[];
    while (!encoder.isComplete) {
      frames.add(encoder.nextPart());
    }

    await wallet.commitPsbtUR(frames);
    await wallet.commitPsbt(base64Encode(BytesUtils.fromHexString(_signedPsbt)));
    await wallet.commitPsbtUR([_signedTransaction]);
    expect(client.sent, [_signedTransaction, _signedTransaction, _signedTransaction]);
  });

  test("the wallet shows what is left after the signed payment is sent", () async {
    client.isOnline = true;
    await wallet.commitPsbtUR([_signedTransaction]);
    await asyncWhen(
      (_) => wallet.balance[CryptoCurrency.bch]!.unconfirmed.amount == BigInt.from(24400),
      timeout: 5000,
    );

    final coin = wallet.unspentCoins.single;
    expect(coin.hash, _txId(_signedTransaction));
    expect(coin.value, 24400);
  });
}
