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

// The first output of [_receivePrevious] pays 100 MUSD instead
const _musd = "905c7a59452f4d2bad9a5d4938dd1c3e08aa77148b34d42ec5d5b7e419216e70";
const _musdPrefix = "ef706e2119e4b7d5c52ed4348b1477aa083e1cdd38495d9aad2b4d2f45597a5c9010";
const _tokenPrevious =
    "0200000001010101010101010101010101010101010101010101010101010101010101010100000000020100ffffff"
    "ff02d20400000000000017a914070707070707070707070707070707070707070787e80300000000000040ef706e21"
    "19e4b7d5c52ed4348b1477aa083e1cdd38495d9aad2b4d2f45597a5c9010fe00e1f50576a914086a977c7dad32a569"
    "96af2ce90a727238d4899888ac00000000";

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

/// The same for a payment with two tokens, one of them with an NFT to a P2SH32 address.
const _signedTokenPsbt =
    "70736274ff0100fd8b010200000003f5e7198f864b9fed1508e2c38429a0396eb246cf9571b2defd6498401e6f0a74"
    "0100000000feffffffbd73e91c153dd4fa0acfff8379cd8b584512c059876ceccfafbd467d20bd47fc0100000000fe"
    "ffffff2391caf1372821039f50d52c12071d5d57fed57356a235623d62fbd9a4345c450000000000feffffff04e803"
    "00000000000040ef706e2119e4b7d5c52ed4348b1477aa083e1cdd38495d9aad2b4d2f45597a5c9010fe204bbc0076"
    "a914111111111111111111111111111111111111111188ace80300000000000049ef201f1e1d1c1b1a191817161514"
    "131211100f0e0d0c0b0a090807060504030201710201ff05aa20333333333333333333333333333333333333333333"
    "333333333333333333333387e80300000000000040ef706e2119e4b7d5c52ed4348b1477aa083e1cdd38495d9aad2b"
    "4d2f45597a5c9010fee095390576a9140f7ccfb41439964c42e9fb881c88afd8df38ad2c88acf8a700000000000019"
    "76a9140f7ccfb41439964c42e9fb881c88afd8df38ad2c88acbe1206000001009e0200000001010101010101010101"
    "010101010101010101010101010101010101010101010100000000020100ffffffff02d20400000000000017a91407"
    "0707070707070707070707070707070707070787e80300000000000040ef706e2119e4b7d5c52ed4348b1477aa083e"
    "1cdd38495d9aad2b4d2f45597a5c9010fe00e1f50576a914086a977c7dad32a56996af2ce90a727238d4899888ac00"
    "00000001076a4730440220079ecccb35a72563091ee100069fe3862e58f3b7868e9dbace7366207ebb527a02203bb7"
    "69f6a7d79f2a5af262f6a0e0d3aa501b886c1363658cd8ecb311ec7fb8ca412102bbe7dbcdf8b2261530a867df7180"
    "b17a90b482f74f2736b8a30d3f756e42e2170001009d02000000010202020202020202020202020202020202020202"
    "02020202020202020202020201000000020101ffffffff02d20400000000000017a914070707070707070707070707"
    "07070707070707078720030000000000003fef201f1e1d1c1b1a191817161514131211100f0e0d0c0b0a0908070605"
    "04030201710201ff0576a914bc0a5ae6adde572ff907ca8a1cc9156bf307516b88ac0000000001076a47304402205c"
    "70c3806c302bf7c1953212f30c5308ec7cf02024b595a06822763c510d872c02200da9aac7f4a192e8e911ca245cef"
    "448a0db5be365b66674f52fab9e980ff5b4141210361ca848a594d2a20710dc57b6c412b28edf97806b1c90e6ddbe4"
    "767bac4e39c20001005702000000010303030303030303030303030303030303030303030303030303030303030303"
    "02000000020102ffffffff01c8af0000000000001976a914ed8539f4ace957235abdf9c3c102be7ef74078cd88ac00"
    "00000001076a4730440220110b28e9f7974ac3e3f19e79d8c3418e472fae29246eea9d8d07f282ce37358902200737"
    "e836250666d1cac0b0f1992ac3bc070b4dedad5ca6a850f1b5020ef5ee8f412103f21ac096d8f3e464ddcb5aac977a"
    "cdf4ca168ebcdbfe8379b1c443d1b9e509370000002202032fd264d3ae1bde35f8e7e92b2eefa72e5acdb70d42a175"
    "6944587e68a1b606e118000000002c00008091000080000000800100000007000000002202032fd264d3ae1bde35f8"
    "e7e92b2eefa72e5acdb70d42a1756944587e68a1b606e118000000002c000080910000800000008001000000070000"
    "0000";
const _signedTokenTransaction =
    "0200000003f5e7198f864b9fed1508e2c38429a0396eb246cf9571b2defd6498401e6f0a74010000006a4730440220"
    "079ecccb35a72563091ee100069fe3862e58f3b7868e9dbace7366207ebb527a02203bb769f6a7d79f2a5af262f6a0"
    "e0d3aa501b886c1363658cd8ecb311ec7fb8ca412102bbe7dbcdf8b2261530a867df7180b17a90b482f74f2736b8a3"
    "0d3f756e42e217feffffffbd73e91c153dd4fa0acfff8379cd8b584512c059876ceccfafbd467d20bd47fc01000000"
    "6a47304402205c70c3806c302bf7c1953212f30c5308ec7cf02024b595a06822763c510d872c02200da9aac7f4a192"
    "e8e911ca245cef448a0db5be365b66674f52fab9e980ff5b4141210361ca848a594d2a20710dc57b6c412b28edf978"
    "06b1c90e6ddbe4767bac4e39c2feffffff2391caf1372821039f50d52c12071d5d57fed57356a235623d62fbd9a434"
    "5c45000000006a4730440220110b28e9f7974ac3e3f19e79d8c3418e472fae29246eea9d8d07f282ce373589022007"
    "37e836250666d1cac0b0f1992ac3bc070b4dedad5ca6a850f1b5020ef5ee8f412103f21ac096d8f3e464ddcb5aac97"
    "7acdf4ca168ebcdbfe8379b1c443d1b9e50937feffffff04e80300000000000040ef706e2119e4b7d5c52ed4348b14"
    "77aa083e1cdd38495d9aad2b4d2f45597a5c9010fe204bbc0076a91411111111111111111111111111111111111111"
    "1188ace80300000000000049ef201f1e1d1c1b1a191817161514131211100f0e0d0c0b0a0908070605040302017102"
    "01ff05aa20333333333333333333333333333333333333333333333333333333333333333387e80300000000000040"
    "ef706e2119e4b7d5c52ed4348b1477aa083e1cdd38495d9aad2b4d2f45597a5c9010fee095390576a9140f7ccfb414"
    "39964c42e9fb881c88afd8df38ad2c88acf8a70000000000001976a9140f7ccfb41439964c42e9fb881c88afd8df38"
    "ad2c88acbe120600";

String _hex(List<int> bytes) => BytesUtils.toHexString(bytes);

String _txId(String rawTx) =>
    _hex(QuickCrypto.sha256DoubleHash(BytesUtils.fromHexString(rawTx)).reversed.toList());

class _FakeClient extends ElectrumClient {
  _FakeClient({required this.changeScriptHash});

  final String changeScriptHash;
  final Map<String, String> transactions = {
    for (final rawTx in [_receivePrevious, _changePrevious, _tokenPrevious]) _txId(rawTx): rawTx,
  };
  final Map<String, List<Map<String, dynamic>>> tokenUnspents = {};
  final List<String> sent = [];
  bool isOnline = false;

  @override
  bool get isConnected => isOnline;

  @override
  Future<Map<String, dynamic>> getBalance(String scriptHash, {bool throwOnError = false}) async =>
      {"confirmed": 0, "unconfirmed": scriptHash == changeScriptHash ? 24400 : 0};

  // An empty answer is what the client gives when the server does not
  @override
  Future<String> getTransactionHex({required String hash}) async => transactions[hash] ?? "";

  // The wallet keeps its coins in BCH when the server does not answer
  @override
  Future<List<Map<String, dynamic>>?> getListUnspent(
    String scriptHash, {
    String? tokenFilter,
  }) async {
    if (tokenFilter == ElectrumClient.tokensOnlyFilter) return tokenUnspents[scriptHash] ?? [];
    if (!isOnline) return null;
    // After the payment only its change is left
    return [
      if (scriptHash == changeScriptHash)
        {"tx_hash": _txId(_signedTransaction), "tx_pos": 4, "value": 24400, "height": 0},
    ];
  }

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

    client = _FakeClient(changeScriptHash: change.getScriptHash(BitcoinCashNetwork.mainnet))
      ..tokenUnspents[receive.getScriptHash(BitcoinCashNetwork.mainnet)] = [
        {
          "height": 900000,
          "tx_hash": _txId(_tokenPrevious),
          "tx_pos": 1,
          "value": 1000,
          "token_data": {"amount": "100000000", "category": _musd},
        },
      ];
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

  test("a payment in a token is a request with the tokens in it", () async {
    final tx = await wallet.createTransaction(
      BitcoinTransactionCredentials(
        [
          OutputInfo(
            address: "bitcoincash:zqg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3zy7m9s3er2",
            sendAll: false,
            isParsedAddress: false,
            cryptoAmount: Money.fromInt(
              12340000,
              DefaultBitcoinCashTokens().initialTokens.firstWhere((e) => e.category == _musd),
            ),
          ),
        ],
        priority: null,
        feeRate: 1,
      ),
    ) as PendingBitcoinTransaction;
    expect(tx.shouldCommitUR(), isTrue);

    final psbt = PsbtV2()..deserializeV0(tx.unsignedPsbt!);
    expect(psbt.getGlobalInputCount(), 2);
    final previous = {for (var i = 0; i < 2; i++) _hex(psbt.getInputNonWitnessUtxo(i)!)};
    expect(previous, contains(_tokenPrevious));

    final scripts = [
      for (var i = 0; i < psbt.getGlobalOutputCount(); i++) _hex(psbt.getOutputScript(i)),
    ];
    expect(scripts, hasLength(3));
    final paid = scripts.indexOf("${_musdPrefix}fe204bbc0076a914${"11" * 20}88ac");
    final tokenChange = scripts.indexWhere((e) => e.startsWith("${_musdPrefix}fee0953905"));
    final change = scripts.indexWhere((e) => e.startsWith("76a914"));
    expect({paid, tokenChange, change}, {0, 1, 2});
    expect(scripts[tokenChange], endsWith(scripts[change]));

    // The device has to know both changes as its own
    bool hasKey(int output) => psbt.outputMaps[output].keys.any((key) => key.startsWith("02"));
    expect([hasKey(paid), hasKey(tokenChange), hasKey(change)], [false, true, true]);

    expect((await tx.commitUR()).keys, ["Cupcake bcur"]);
  });

  test("a payment fails when the server does not send a previous transaction", () async {
    client.transactions.remove(_txId(_changePrevious));
    await expectLater(pay(), throwsA(isA<ServerResponseException>()));
  });

  Future<void> expectSentUnchanged(String signedPsbt, String signedTransaction) async {
    final cbor = CBOREncoder()
      ..encodeBytes(Uint8List.fromList(BytesUtils.fromHexString(signedPsbt)));
    final encoder = UREncoder(UR("psbt", cbor.getBytes()), 120);
    final frames = <String>[];
    while (!encoder.isComplete) {
      frames.add(encoder.nextPart());
    }

    await wallet.commitPsbtUR(frames);
    await wallet.commitPsbt(base64Encode(BytesUtils.fromHexString(signedPsbt)));
    await wallet.commitPsbtUR([signedTransaction]);
    expect(client.sent, [signedTransaction, signedTransaction, signedTransaction]);
  }

  test("the signed payment is sent byte for byte", () async {
    await expectSentUnchanged(_signedPsbt, _signedTransaction);
  });

  test("the signed payment in tokens is sent byte for byte", () async {
    await expectSentUnchanged(_signedTokenPsbt, _signedTokenTransaction);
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
