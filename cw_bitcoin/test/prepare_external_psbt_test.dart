import 'dart:typed_data';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import 'package:cw_bitcoin/bitcoin_wallet.dart';
import 'package:cw_bitcoin/electrum.dart';
import 'package:cw_bitcoin/prepare_external_psbt.dart';
import 'package:cw_bitcoin/psbt/signer.dart' as psbt_signer show PsbtSigner, UtxoWithPrivateKey;
import 'package:cw_bitcoin/psbt/transaction_builder.dart';
import 'package:cw_bitcoin/psbt/v0_deserialize.dart';
import 'package:cw_bitcoin/utils.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/coin_control/coin_selection.dart';
import 'package:cw_core/coin_control/frozen_coins_store.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/encryption_file_utils.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_bitcoin/psbt.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:cw_core/db/sqlite.dart' as sqlite;

final _master = Bip32Slip10Secp256k1.fromSeed(
  Uint8List.fromList(List<int>.generate(64, (i) => i + 1)),
);
final _foreignMaster = Bip32Slip10Secp256k1.fromSeed(
  Uint8List.fromList(List<int>.generate(64, (i) => i + 101)),
);
final _receiveHd = _master.derivePath("m/84'/0'/0'/0") as Bip32Slip10Secp256k1;
final _foreignHd = _foreignMaster.derivePath("m/84'/0'/0'/0") as Bip32Slip10Secp256k1;

final _ownAddress = generateP2WPKHAddress(
  hd: _receiveHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);
final _ownChangeAddress = generateP2WPKHAddress(
  hd: _receiveHd,
  network: BitcoinNetwork.mainnet,
  index: 1,
);
final _expectedAddress = generateP2WPKHAddress(
  hd: _foreignHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);
final _extraAddress = generateP2WPKHAddress(
  hd: _foreignHd,
  network: BitcoinNetwork.mainnet,
  index: 1,
);
final _ownPrivateKey = generateECPrivate(
  hd: _receiveHd,
  network: BitcoinNetwork.mainnet,
  index: 0,
);

const _squidPsbtHex =
    "70736274ff0100be0200000001795e98c448c8172dabe9c1fa1cbd75da1c6779babb1ba319c466ad0bb75026ac0300000000ffffffff035a760000000000001600144cee68841293504157770aace4320d91b925768c0000000000000000446a42307865663164343834303232353130643230633562373037666338303962303930653265616433363566323638656334393933316432636435306331363935353364c49d020000000000160014edb6e921a7a0e714458d378ebc922ce42b92d493000000000001011f0015030000000000160014edb6e921a7a0e714458d378ebc922ce42b92d49300000000";
const _squidInputTxid = "ac2650b70bad66c419a31bbbba79671cda75bd1cfac1e9ab2d17c848c4985e79";
const _squidOpReturnScriptHex =
    "6a42307865663164343834303232353130643230633562373037666338303962303930653265616433363566323638656334393933316432636435306331363935353364";
final _testTxid = List.filled(64, "b").join();

List<int> _varInt(int value) {
  if (value < 0xfd) {
    return [value];
  }
  if (value <= 0xffff) {
    return [0xfd, value & 0xff, (value >> 8) & 0xff];
  }
  if (value <= 0xffffffff) {
    return [0xfe, value & 0xff, (value >> 8) & 0xff, (value >> 16) & 0xff, (value >> 24) & 0xff];
  }
  return [
    0xff,
    ..._u64(value),
  ];
}

List<int> _u32(int value) => [
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];

List<int> _u64(int value) => [
  for (var i = 0; i < 8; i++) (value >> (8 * i)) & 0xff,
];

List<int> _p2wpkhScript(String address) => _address(address).toScriptPubKey().toBytes();

Uint8List _rawV0Psbt({
  required String inputTxid,
  required int inputVout,
  required String inputAddress,
  required int inputValue,
  required List<({List<int> script, int value})> outputs,
}) {
  final inputScript = _p2wpkhScript(inputAddress);
  final rawTx = <int>[
    ..._u32(2),
    ..._varInt(1),
    ...BytesUtils.fromHexString(inputTxid).reversed,
    ..._u32(inputVout),
    0x00,
    ..._u32(0xffffffff),
    ..._varInt(outputs.length),
    for (final output in outputs) ...[
      ..._u64(output.value),
      ..._varInt(output.script.length),
      ...output.script,
    ],
    ..._u32(0),
  ];
  final witnessUtxo = <int>[
    ..._u64(inputValue),
    ..._varInt(inputScript.length),
    ...inputScript,
  ];
  return Uint8List.fromList(<int>[
    0x70, 0x73, 0x62, 0x74, 0xff,
    0x01, 0x00, ..._varInt(rawTx.length), ...rawTx, 0x00,
    0x01, 0x01, ..._varInt(witnessUtxo.length), ...witnessUtxo, 0x00,
    for (var i = 0; i < outputs.length; i++) 0x00,
  ]);
}

List<int> _psbtKeyValue(int keyType, List<int> value) => [
  0x01,
  keyType,
  ..._varInt(value.length),
  ...value,
];

Uint8List _rawV2Psbt({
  required String inputTxid,
  required int inputVout,
  required String inputAddress,
  required int inputValue,
  required List<({List<int> script, int value})> outputs,
  BtcTransaction? previousTx,
}) {
  final inputScript = _p2wpkhScript(inputAddress);
  final witnessUtxo = <int>[
    ..._u64(inputValue),
    ..._varInt(inputScript.length),
    ...inputScript,
  ];
  return Uint8List.fromList(<int>[
    0x70, 0x73, 0x62, 0x74, 0xff,
    ..._psbtKeyValue(0x02, _u32(2)),
    ..._psbtKeyValue(0x03, _u32(0)),
    ..._psbtKeyValue(0x04, _varInt(1)),
    ..._psbtKeyValue(0x05, _varInt(outputs.length)),
    ..._psbtKeyValue(0xfb, _u32(2)),
    0x00,
    ..._psbtKeyValue(0x0e, BytesUtils.fromHexString(inputTxid).reversed.toList()),
    ..._psbtKeyValue(0x0f, _u32(inputVout)),
    ..._psbtKeyValue(0x10, _u32(0xffffffff)),
    if (previousTx != null)
      ..._psbtKeyValue(0x00, BytesUtils.fromHexString(previousTx.serialize())),
    ..._psbtKeyValue(0x01, witnessUtxo),
    0x00,
    for (final output in outputs) ...[
      ..._psbtKeyValue(0x03, _u64(output.value)),
      ..._psbtKeyValue(0x04, output.script),
      0x00,
    ],
  ]);
}

psbt_signer.UtxoWithPrivateKey _walletUtxo({
  required String inputAddress,
  required String txid,
  required int vout,
  required int value,
  ECPrivate? privateKey,
}) {
  final key = privateKey ?? _ownPrivateKey;
  return psbt_signer.UtxoWithPrivateKey(
    utxo: BitcoinUtxo(
      txHash: txid,
      value: BigInt.from(value),
      vout: vout,
      scriptType: SegwitAddresType.p2wpkh,
    ),
    ownerDetails: UtxoAddressDetails(
      publicKey: key.getPublic().toHex(),
      address: _address(inputAddress),
    ),
    privateKey: key,
  );
}

PreparedExternalPsbt _prepareRaw({
  required List<({List<int> script, int value})> outputs,
  required int expectedAmount,
  String? expectedAddress,
  int inputValue = 100000,
  String? inputAddress,
  int inputVout = 0,
}) {
  final address = inputAddress ?? _ownAddress;
  return prepareExternalPsbt(
    psbtHex: BytesUtils.toHexString(
      _rawV0Psbt(
        inputTxid: _testTxid,
        inputVout: inputVout,
        inputAddress: address,
        inputValue: inputValue,
        outputs: outputs,
      ),
    ),
    walletUtxos: [
      _walletUtxo(
        inputAddress: address,
        txid: _testTxid,
        vout: inputVout,
        value: inputValue,
      ),
    ],
    ownAddresses: {address, _ownAddress, _ownChangeAddress},
    network: BitcoinNetwork.mainnet,
    expectedAddress: expectedAddress,
    expectedAmount: BigInt.from(expectedAmount),
  );
}

PreparedExternalPsbt _prepareRawV2({
  required List<({List<int> script, int value})> outputs,
  required int expectedAmount,
  String? expectedAddress,
  int inputValue = 100000,
  String? inputAddress,
  int inputVout = 0,
}) {
  final address = inputAddress ?? _ownAddress;
  return prepareExternalPsbt(
    psbtHex: BytesUtils.toHexString(
      _rawV2Psbt(
        inputTxid: _testTxid,
        inputVout: inputVout,
        inputAddress: address,
        inputValue: inputValue,
        outputs: outputs,
      ),
    ),
    walletUtxos: [
      _walletUtxo(
        inputAddress: address,
        txid: _testTxid,
        vout: inputVout,
        value: inputValue,
      ),
    ],
    ownAddresses: {address, _ownAddress, _ownChangeAddress},
    network: BitcoinNetwork.mainnet,
    expectedAddress: expectedAddress,
    expectedAmount: BigInt.from(expectedAmount),
  );
}

Matcher _psbtError(String message) => throwsA(
  isA<TransactionGenerationException>().having(
    (e) => e.message,
    "message",
    contains(message),
  ),
);

BitcoinBaseAddress _address(String value) =>
    BitcoinAddress(value, network: BitcoinNetwork.mainnet).baseAddress;

BtcTransaction _previousTx(String address, {int value = 100000}) => BtcTransaction(
  inputs: [
    TxInput(
      txId: List.filled(64, "1").join(),
      txIndex: 0,
      scriptSig: Script(script: []),
    ),
  ],
  outputs: [
    TxOutput(
      amount: BigInt.from(value),
      scriptPubKey: _address(address).toScriptPubKey(),
    ),
  ],
);

class _Fixture {
  _Fixture({
    String? inputAddress,
    String? changeAddress,
    this.inputValue = 100000,
    this.expectedValue = 50000,
    this.changeValue = 49000,
    this.includeDeposit = true,
    this.extraOutputs = const [],
  }) : inputAddress = inputAddress ?? _ownAddress,
       changeAddress = changeAddress ?? _ownChangeAddress {
    previousTx = _previousTx(this.inputAddress, value: inputValue);
    final input = PSBTReadyUtxoWithAddress(
      utxo: BitcoinUtxo(
        txHash: previousTx.txId(),
        value: BigInt.from(inputValue),
        vout: 0,
        scriptType: SegwitAddresType.p2wpkh,
      ),
      rawTx: previousTx.serialize(),
      ownerDetails: UtxoAddressDetails(
        publicKey: _ownPrivateKey.getPublic().toHex(),
        address: _address(this.inputAddress),
      ),
      ownerDerivationPath: "m/84'/0'/0'/0/0",
      ownerMasterFingerprint: Uint8List(4),
      ownerPublicKey: _ownPrivateKey.getPublic().toHex(),
    );
    final outputs = <PSBTReadyBitcoinOutput>[
      if (includeDeposit)
        PSBTReadyBitcoinOutput(
          address: _address(_expectedAddress),
          value: BigInt.from(expectedValue),
        ),
      PSBTReadyBitcoinOutput(
        address: _address(this.changeAddress),
        value: BigInt.from(changeValue),
        isChange: true,
      ),
      for (final extra in extraOutputs)
        PSBTReadyBitcoinOutput(
          address: _address(extra.address),
          value: BigInt.from(extra.value),
        ),
    ];
    final psbt = PSBTTransactionBuild(
      inputs: [input],
      outputs: outputs,
      enableRBF: true,
    ).psbt;
    psbtHex = BytesUtils.toHexString(psbt.asPsbtV0());
    final walletUtxo = psbt_signer.UtxoWithPrivateKey(
      utxo: BitcoinUtxo(
        txHash: previousTx.txId(),
        value: BigInt.from(inputValue),
        vout: 0,
        scriptType: SegwitAddresType.p2wpkh,
      ),
      ownerDetails: UtxoAddressDetails(
        publicKey: _ownPrivateKey.getPublic().toHex(),
        address: _address(_ownAddress),
      ),
      privateKey: _ownPrivateKey,
    );
    walletUtxos = [walletUtxo];
  }

  final String inputAddress;
  final String changeAddress;
  final int inputValue;
  final int expectedValue;
  final int changeValue;
  final bool includeDeposit;
  final List<({String address, int value})> extraOutputs;
  late final BtcTransaction previousTx;
  late final String psbtHex;
  late final List<psbt_signer.UtxoWithPrivateKey> walletUtxos;
}

final _ownAddresses = {_ownAddress, _ownChangeAddress};

class _FakeFrozenCoinsStore implements FrozenCoinsStore {
  @override
  Future<Set<String>> frozenIds(int walletInfoId) async => const {};

  @override
  Future<void> setFrozen(int walletInfoId, String id, bool frozen) async {}

  @override
  Future<void> deleteWallet(int walletInfoId) async {}
}

class _FakeElectrumClient extends ElectrumClient {
  String? broadcasted;

  @override
  Future<String> broadcastTransaction({
    required String transactionRaw,
    BasedUtxoNetwork? network,
    Function(int)? idCallback,
  }) async {
    broadcasted = transactionRaw;
    return "broadcast-id";
  }
}

BitcoinWallet _wallet({BasedUtxoNetwork? network = BitcoinNetwork.mainnet}) {
  final walletInfo = WalletInfo.external(
    id: "external_psbt_test",
    name: "external_psbt_test",
    type: WalletType.bitcoin,
    isRecovery: false,
    restoreHeight: 0,
    date: DateTime(2026),
    dirPath: "",
    path: "",
    address: _ownAddress,
  );
  return BitcoinWallet(
    password: "",
    walletInfo: walletInfo,
    derivationInfo: DerivationInfo(
      derivationType: DerivationType.bip39,
      derivationPath: "m/84'/0'/0'",
    ),
    encryptionFileUtils: encryptionFileUtilsFor(false),
    seedBytes: Uint8List.fromList(List<int>.generate(64, (i) => i + 1)),
    networkParam: network,
    initialAddresses: [
      BitcoinAddressRecord(
        _ownAddress,
        index: 0,
        type: SegwitAddresType.p2wpkh,
        network: BitcoinNetwork.mainnet,
      ),
      BitcoinAddressRecord(
        _ownChangeAddress,
        index: 1,
        isHidden: true,
        type: SegwitAddresType.p2wpkh,
        network: BitcoinNetwork.mainnet,
      ),
    ],
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    final database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute(
      "CREATE TABLE IF NOT EXISTS walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
    sqlite.db = database;
  });

  tearDownAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await sqlite.db?.close();
    sqlite.db = null;
  });

  test("accepts the real Squid PSBT with its OP_RETURN output", () {
    final psbt = PsbtV2()
      ..deserializeV0(Uint8List.fromList(BytesUtils.fromHexString(_squidPsbtHex)));
    expect(psbt.getGlobalInputCount(), 1);
    expect(psbt.getGlobalOutputCount(), 3);
    final witnessUtxo = psbt.getInputWitnessUtxo(0)!;
    expect(
      BigintUtils.fromBytes(witnessUtxo.$1, byteOrder: Endian.little),
      BigInt.from(201984),
    );
    final inputScript = witnessUtxo.$2;
    final inputAddress = addressFromOutputScript(
      Script.fromRaw(byteData: inputScript),
      BitcoinNetwork.mainnet,
    );
    expect(psbt.getInputOutputIndex(0), 3);
    expect(
      BytesUtils.toHexString(psbt.getInputPreviousTxid(0).reversed.toList()),
      _squidInputTxid,
    );

    final outputScripts = [
      for (var i = 0; i < psbt.getGlobalOutputCount(); i++) psbt.getOutputScript(i),
    ];
    final outputAmounts = [
      for (var i = 0; i < psbt.getGlobalOutputCount(); i++) psbt.getOutputAmount(i),
    ];
    expect(outputAmounts, [30298, 0, 171460]);
    expect(
      BytesUtils.toHexString(outputScripts[1]),
      _squidOpReturnScriptHex,
    );
    expect(outputScripts[2], inputScript);
    final depositAddress = addressFromOutputScript(
      Script.fromRaw(byteData: outputScripts[0]),
      BitcoinNetwork.mainnet,
    );
    final totalOutput = outputAmounts.fold<int>(0, (sum, amount) => sum + amount);
    expect(201984 - totalOutput, 226);

    // The real key is not in this test. The dummy key makes a signature that is
    // not valid on-chain; prepareExternalPsbt does not verify it.
    final walletUtxo = psbt_signer.UtxoWithPrivateKey(
      utxo: BitcoinUtxo(
        txHash: _squidInputTxid,
        value: BigInt.from(201984),
        vout: 3,
        scriptType: SegwitAddresType.p2wpkh,
      ),
      ownerDetails: UtxoAddressDetails(
        publicKey: _ownPrivateKey.getPublic().toHex(),
        address: _address(inputAddress),
      ),
      privateKey: _ownPrivateKey,
    );

    for (final expectedAddress in [null, depositAddress]) {
      final prepared = prepareExternalPsbt(
        psbtHex: _squidPsbtHex,
        walletUtxos: [walletUtxo],
        ownAddresses: {inputAddress},
        network: BitcoinNetwork.mainnet,
        expectedAddress: expectedAddress,
        expectedAmount: BigInt.from(30298),
      );
      expect(prepared.fee, BigInt.from(226));
      expect(prepared.hasChange, isTrue);
      expect(prepared.transaction.outputs, hasLength(3));
      expect(prepared.transaction.outputs[0].amount, BigInt.from(30298));
      expect(prepared.transaction.outputs[1].amount, BigInt.zero);
      expect(prepared.transaction.outputs[2].amount, BigInt.from(171460));
      expect(
        BytesUtils.toHexString(prepared.transaction.outputs[1].scriptPubKey.toBytes()),
        _squidOpReturnScriptHex,
      );
      expect(
        prepared.transaction.outputs[2].scriptPubKey.toBytes(),
        inputScript,
      );
    }
  });

  test("signs and finalises a fixture PSBT without changing its unsigned transaction", () {
    final fixture = _Fixture();
    final originalPsbt = PsbtV2()..deserializeV0(Uint8List.fromList(BytesUtils.fromHexString(fixture.psbtHex)));
    final originalUnsigned = BtcTransaction.fromRaw(
      BytesUtils.toHexString(
        psbt_signer.PsbtSigner(originalPsbt).extractUnsignedTX(getSegwit: false),
      ),
    );

    final prepared = prepareExternalPsbt(
      psbtHex: fixture.psbtHex,
      walletUtxos: fixture.walletUtxos,
      ownAddresses: _ownAddresses,
      network: BitcoinNetwork.mainnet,
      expectedAddress: _expectedAddress,
      expectedAmount: BigInt.from(50000),
    );

    expect(prepared.fee, BigInt.from(1000));
    expect(prepared.hasChange, isTrue);
    expect(prepared.hasTaprootInputs, isFalse);
    expect(prepared.finalizedPsbtHex.startsWith("70736274ff"), isTrue);
    expect(prepared.transaction.hasSegwit, isTrue);
    expect(prepared.transaction.inputs.single.txId, fixture.previousTx.txId());
    expect(prepared.transaction.inputs.single.txIndex, 0);
    expect(prepared.transaction.outputs, hasLength(2));
    expect(prepared.transaction.outputs[0].amount, BigInt.from(50000));
    expect(
      prepared.transaction.outputs[0].scriptPubKey.toBytes(),
      _address(_expectedAddress).toScriptPubKey().toBytes(),
    );

    final finalized = PsbtV2()..deserializeV0(Uint8List.fromList(BytesUtils.fromHexString(prepared.finalizedPsbtHex)));
    final finalizedUnsigned = BtcTransaction.fromRaw(
      BytesUtils.toHexString(
        psbt_signer.PsbtSigner(finalized).extractUnsignedTX(getSegwit: false),
      ),
    );
    expect(finalizedUnsigned.version, originalUnsigned.version);
    expect(finalizedUnsigned.locktime, originalUnsigned.locktime);
    expect(finalizedUnsigned.inputs, hasLength(originalUnsigned.inputs.length));
    for (var i = 0; i < originalUnsigned.inputs.length; i++) {
      expect(finalizedUnsigned.inputs[i].txId, originalUnsigned.inputs[i].txId);
      expect(finalizedUnsigned.inputs[i].txIndex, originalUnsigned.inputs[i].txIndex);
      expect(finalizedUnsigned.inputs[i].sequence, originalUnsigned.inputs[i].sequence);
    }
    expect(finalizedUnsigned.outputs, hasLength(originalUnsigned.outputs.length));
    for (var i = 0; i < originalUnsigned.outputs.length; i++) {
      expect(finalizedUnsigned.outputs[i].amount, originalUnsigned.outputs[i].amount);
      expect(
        finalizedUnsigned.outputs[i].scriptPubKey.toBytes(),
        originalUnsigned.outputs[i].scriptPubKey.toBytes(),
      );
    }
    expect(finalized.getInputFinalScriptwitness(0), isNotEmpty);
  });

  test("accepts change going back to the input address", () {
    final fixture = _Fixture(changeAddress: _ownAddress);
    final prepared = prepareExternalPsbt(
      psbtHex: fixture.psbtHex,
      walletUtxos: fixture.walletUtxos,
      ownAddresses: _ownAddresses,
      network: BitcoinNetwork.mainnet,
      expectedAddress: _expectedAddress,
      expectedAmount: BigInt.from(50000),
    );

    expect(prepared.fee, BigInt.from(1000));
    expect(prepared.hasChange, isTrue);
    expect(prepared.transaction.outputs, hasLength(2));
    expect(
      prepared.transaction.outputs[1].scriptPubKey.toBytes(),
      _address(_ownAddress).toScriptPubKey().toBytes(),
    );
  });

  test("rejects a foreign input", () {
    final fixture = _Fixture();
    final foreignTx = _previousTx(_extraAddress);
    final foreignUtxo = psbt_signer.UtxoWithPrivateKey(
      utxo: BitcoinUtxo(
        txHash: foreignTx.txId(),
        value: BigInt.from(100000),
        vout: 0,
        scriptType: SegwitAddresType.p2wpkh,
      ),
      ownerDetails: UtxoAddressDetails(
        publicKey: _ownPrivateKey.getPublic().toHex(),
        address: _address(_extraAddress),
      ),
      privateKey: _ownPrivateKey,
    );
    final foreignInput = PSBTReadyUtxoWithAddress(
      utxo: foreignUtxo.utxo,
      rawTx: foreignTx.serialize(),
      ownerDetails: foreignUtxo.ownerDetails,
      ownerDerivationPath: "m/84'/0'/0'/0/1",
      ownerMasterFingerprint: Uint8List(4),
      ownerPublicKey: _ownPrivateKey.getPublic().toHex(),
    );
    final psbt = PSBTTransactionBuild(
      inputs: [foreignInput],
      outputs: [
        PSBTReadyBitcoinOutput(
          address: _address(_expectedAddress),
          value: BigInt.from(50000),
        ),
      ],
      enableRBF: true,
    ).psbt;

    expect(
      () => prepareExternalPsbt(
        psbtHex: BytesUtils.toHexString(psbt.asPsbtV0()),
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
  });

  test("rejects a previous output that does not match the wallet UTXO", () {
    final fixture = _Fixture(inputAddress: _extraAddress);
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
  });

  test("rejects an unexpected output", () {
    final fixture = _Fixture(
      expectedValue: 50000,
      changeValue: 30000,
      extraOutputs: [(address: _extraAddress, value: 19000)],
    );
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("output"),
        ),
      ),
    );
  });

  test("rejects a wrong deposit amount", () {
    final fixture = _Fixture();
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(40000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("amount"),
        ),
      ),
    );
  });

  test("rejects a wrong deposit address", () {
    final fixture = _Fixture();
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _extraAddress,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("output"),
        ),
      ),
    );
  });

  test("rejects a fee above the allowed maximum", () {
    final fixture = _Fixture(
      expectedValue: 50000,
      changeValue: 49000,
      inputValue: 120000,
      extraOutputs: const [],
    );
    // input 120000 - expected 50000 - change 49000 = 21000 sats: 42% of deposit.
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("fee"),
        ),
      ),
    );
  });

  test("rejects an input amount that differs from the wallet's coin", () {
    expect(
      () => prepareExternalPsbt(
        psbtHex: BytesUtils.toHexString(
          _rawV2Psbt(
            inputTxid: _testTxid,
            inputVout: 0,
            inputAddress: _ownAddress,
            inputValue: 100000,
            outputs: [
              (script: _p2wpkhScript(_expectedAddress), value: 50000),
              (script: _p2wpkhScript(_ownAddress), value: 49000),
            ],
          ),
        ),
        // the wallet's coin is worth more, the difference would go to the fee
        walletUtxos: [
          _walletUtxo(inputAddress: _ownAddress, txid: _testTxid, vout: 0, value: 900000),
        ],
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      _psbtError("previous output does not match the wallet UTXO"),
    );
  });

  test("rejects a previous transaction that is not the one being spent", () {
    expect(
      () => prepareExternalPsbt(
        psbtHex: BytesUtils.toHexString(
          _rawV2Psbt(
            inputTxid: _testTxid,
            inputVout: 0,
            inputAddress: _ownAddress,
            inputValue: 100000,
            previousTx: _previousTx(_ownAddress),
            outputs: [
              (script: _p2wpkhScript(_expectedAddress), value: 50000),
              (script: _p2wpkhScript(_ownAddress), value: 49000),
            ],
          ),
        ),
        walletUtxos: [
          _walletUtxo(inputAddress: _ownAddress, txid: _testTxid, vout: 0, value: 100000),
        ],
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      _psbtError("previous transaction does not match its outpoint"),
    );
  });

  test("rejects a fee of zero or less", () {
    for (final change in [50000, 51000]) {
      expect(
        () => _prepareRawV2(
          outputs: [
            (script: _p2wpkhScript(_expectedAddress), value: 50000),
            (script: _p2wpkhScript(_ownAddress), value: change),
          ],
          expectedAddress: _expectedAddress,
          expectedAmount: 50000,
        ),
        _psbtError("fee must be positive"),
      );
    }
  });

  test("caps the fee at 0.01 BTC also for a large deposit", () {
    PreparedExternalPsbt prepare(int fee) => _prepareRawV2(
      inputValue: 20000000 + fee,
      outputs: [(script: _p2wpkhScript(_expectedAddress), value: 20000000)],
      expectedAddress: _expectedAddress,
      expectedAmount: 20000000,
    );

    expect(prepare(1000000).fee, BigInt.from(1000000));
    expect(() => prepare(1000001), _psbtError("fee exceeds the allowed maximum"));
  });

  test("rejects a deposit that is paid twice to the expected address", () {
    expect(
      () => _prepareRawV2(
        inputValue: 101000,
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("multiple expected deposit outputs"),
    );
  });

  test("rejects a non-mainnet network", () {
    final fixture = _Fixture();
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.testnet,
        expectedAddress: _expectedAddress,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
  });

  test("accepts one foreign output of the exact amount plus wallet change when expectedAddress is null", () {
    final fixture = _Fixture();
    final prepared = prepareExternalPsbt(
      psbtHex: fixture.psbtHex,
      walletUtxos: fixture.walletUtxos,
      ownAddresses: _ownAddresses,
      network: BitcoinNetwork.mainnet,
      expectedAmount: BigInt.from(50000),
    );

    expect(prepared.fee, BigInt.from(1000));
    expect(prepared.hasChange, isTrue);
    expect(prepared.transaction.outputs, hasLength(2));
  });

  test("rejects two foreign outputs when expectedAddress is null", () {
    final fixture = _Fixture(
      inputValue: 150000,
      expectedValue: 50000,
      changeValue: 49000,
      extraOutputs: [(address: _extraAddress, value: 50000)],
    );
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("multiple expected deposit outputs"),
        ),
      ),
    );
  });

  test("rejects one foreign output with the wrong amount when expectedAddress is null", () {
    final fixture = _Fixture();
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAmount: BigInt.from(40000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("amount"),
        ),
      ),
    );
  });

  test("rejects no foreign output when expectedAddress is null", () {
    final fixture = _Fixture(
      inputValue: 50000,
      changeValue: 49000,
      includeDeposit: false,
    );
    expect(
      () => prepareExternalPsbt(
        psbtHex: fixture.psbtHex,
        walletUtxos: fixture.walletUtxos,
        ownAddresses: _ownAddresses,
        network: BitcoinNetwork.mainnet,
        expectedAmount: BigInt.from(50000),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("no expected deposit output"),
        ),
      ),
    );
  });

  test("signs, finalises and broadcasts a PSBT with an OP_RETURN output", () async {
    final opReturnScript = BytesUtils.fromHexString(_squidOpReturnScriptHex);
    final depositScript = _p2wpkhScript(_expectedAddress);
    final changeScript = _p2wpkhScript(_ownAddress);
    final psbtHex = BytesUtils.toHexString(
      _rawV0Psbt(
        inputTxid: _testTxid,
        inputVout: 0,
        inputAddress: _ownAddress,
        inputValue: 100000,
        outputs: [
          (script: depositScript, value: 50000),
          (script: opReturnScript, value: 0),
          (script: changeScript, value: 49000),
        ],
      ),
    );

    final prepared = prepareExternalPsbt(
      psbtHex: psbtHex,
      walletUtxos: [
        _walletUtxo(
          inputAddress: _ownAddress,
          txid: _testTxid,
          vout: 0,
          value: 100000,
        ),
      ],
      ownAddresses: _ownAddresses,
      network: BitcoinNetwork.mainnet,
      expectedAddress: _expectedAddress,
      expectedAmount: BigInt.from(50000),
    );
    expect(prepared.fee, BigInt.from(1000));
    expect(prepared.hasChange, isTrue);
    final tx = prepared.transaction;
    expect(tx.outputs, hasLength(3));
    expect(tx.outputs[0].amount, BigInt.from(50000));
    expect(tx.outputs[1].amount, BigInt.zero);
    expect(tx.outputs[2].amount, BigInt.from(49000));
    expect(
      BytesUtils.toHexString(tx.outputs[1].scriptPubKey.toBytes()),
      _squidOpReturnScriptHex,
    );
    expect(tx.outputs[2].scriptPubKey.toBytes(), changeScript);

    final stack = tx.witnesses.single.stack;
    expect(stack, hasLength(2));
    final signature = BytesUtils.fromHexString(stack[0]);
    final pubkey = ECPublic.fromBytes(BytesUtils.fromHexString(stack[1]));
    final digest = tx.getTransactionSegwitDigit(
      txInIndex: 0,
      script: pubkey.toP2pkhAddress().toScriptPubKey(),
      amount: BigInt.from(100000),
    );
    expect(
      pubkey.verifyTransaactionSignature(digest, signature.sublist(0, signature.length - 1)),
      isTrue,
    );

    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final originalFrozenStore = FrozenCoinsStore.instance;
    FrozenCoinsStore.instance = _FakeFrozenCoinsStore();
    addTearDown(() => FrozenCoinsStore.instance = originalFrozenStore);
    final wallet = _wallet();
    final record = BitcoinAddressRecord(
      _ownAddress,
      index: 0,
      type: SegwitAddresType.p2wpkh,
      network: BitcoinNetwork.mainnet,
    );
    wallet.unspentCoins = [BitcoinUnspent(record, _testTxid, 100000, 0)];
    final client = _FakeElectrumClient();
    wallet.electrumClient = client;

    final pending = await wallet.signAndPrepareExternalPsbt(
      psbtHex,
      expectedAddress: _expectedAddress,
      expectedAmount: Money.fromInt(50000, CryptoCurrency.btc),
    );
    final broadcastTx = BtcTransaction.fromRaw(pending.hex);
    expect(broadcastTx.outputs, hasLength(3));
    expect(broadcastTx.outputs[0].amount, BigInt.from(50000));
    expect(broadcastTx.outputs[1].amount, BigInt.zero);
    expect(broadcastTx.outputs[2].amount, BigInt.from(49000));
    expect(
      BytesUtils.toHexString(broadcastTx.outputs[1].scriptPubKey.toBytes()),
      _squidOpReturnScriptHex,
    );
    expect(broadcastTx.outputs[2].scriptPubKey.toBytes(), changeScript);

    await pending.commit();
    expect(client.broadcasted, pending.hex);
    final committed = BtcTransaction.fromRaw(client.broadcasted!);
    expect(committed.outputs, hasLength(3));
    expect(committed.outputs[0].scriptPubKey.toBytes(), depositScript);
    expect(
      BytesUtils.toHexString(committed.outputs[1].scriptPubKey.toBytes()),
      _squidOpReturnScriptHex,
    );
    expect(committed.outputs[2].scriptPubKey.toBytes(), changeScript);
  });

  test("accepts an OP_RETURN in a PSBT v2 and preserves its script", () {
    final opReturnScript = BytesUtils.fromHexString(_squidOpReturnScriptHex);
    final prepared = _prepareRawV2(
      outputs: [
        (script: _p2wpkhScript(_expectedAddress), value: 50000),
        (script: opReturnScript, value: 0),
        (script: _p2wpkhScript(_ownAddress), value: 49000),
      ],
      expectedAddress: _expectedAddress,
      expectedAmount: 50000,
    );
    expect(prepared.fee, BigInt.from(1000));
    expect(prepared.hasChange, isTrue);
    expect(prepared.transaction.outputs, hasLength(3));
    expect(
      BytesUtils.toHexString(prepared.transaction.outputs[1].scriptPubKey.toBytes()),
      _squidOpReturnScriptHex,
    );
  });

  test("rejects two OP_RETURN outputs", () {
    expect(
      () => _prepareRawV2(
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: [0x6a, 0x02, 0x11, 0x22], value: 0),
          (script: [0x6a, 0x02, 0x33, 0x44], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("multiple data outputs"),
    );
  });

  test("rejects an OP_RETURN output with nonzero value", () {
    for (final value in [1, 50000]) {
      expect(
        () => _prepareRawV2(
          outputs: [
            (script: _p2wpkhScript(_expectedAddress), value: 50000),
            (script: [0x6a, 0x02, 0x11, 0x22], value: value),
            (script: _p2wpkhScript(_ownAddress), value: 49000),
          ],
          expectedAddress: _expectedAddress,
          expectedAmount: 50000,
        ),
        _psbtError("must have zero value"),
      );
    }
  });

  test("rejects OP_RETURN with trailing opcodes or two pushes", () {
    expect(
      () => _prepareRawV2(
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: [0x6a, 0x01, 0x22, 0x51], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("OP_RETURN with one direct push"),
    );
    expect(
      () => _prepareRawV2(
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: [0x6a, 0x01, 0x22, 0x01, 0x33], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("OP_RETURN with one direct push"),
    );
  });

  test("rejects a bare OP_RETURN", () {
    expect(
      () => _prepareRawV2(
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: const [0x6a], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("OP_RETURN with one direct push"),
    );
  });

  test("rejects a truncated OP_RETURN push even when the parser repairs it", () {
    final truncated = <int>[0x6a, 0x42, ...List.filled(60, 0x11)];
    expect(
      () => _prepareRaw(
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: truncated, value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("raw unsigned transaction does not match"),
    );
  });

  test("rejects non-minimal OP_PUSHDATA1 and large pushes", () {
    for (final entry in <({List<int> script, String message})>[
      (
        script: [0x6a, 0x4c, 0x42, ...List.filled(66, 0x11)],
        message: "OP_RETURN with one direct push",
      ),
      (
        script: [0x6a, 0x4c, 0x4c, ...List.filled(76, 0x11)],
        message: "could not be decoded",
      ),
      (
        script: [0x6a, 0x4c, 0x50, ...List.filled(80, 0x11)],
        message: "raw unsigned transaction does not match",
      ),
      (
        script: [0x6a, 0x4c, 0x51, ...List.filled(81, 0x11)],
        message: "raw unsigned transaction does not match",
      ),
    ]) {
      expect(
        () => _prepareRaw(
          outputs: [
            (script: _p2wpkhScript(_expectedAddress), value: 50000),
            (script: entry.script, value: 0),
            (script: _p2wpkhScript(_ownAddress), value: 49000),
          ],
          expectedAddress: _expectedAddress,
          expectedAmount: 50000,
        ),
        _psbtError(entry.message),
      );
      expect(
        () => _prepareRawV2(
          outputs: [
            (script: _p2wpkhScript(_expectedAddress), value: 50000),
            (script: entry.script, value: 0),
            (script: _p2wpkhScript(_ownAddress), value: 49000),
          ],
          expectedAddress: _expectedAddress,
          expectedAmount: 50000,
        ),
        _psbtError("OP_RETURN with one direct push"),
      );
    }
  });

  test("rejects a non-minimal single-byte push", () {
    for (final byte in [0x01, 0x10, 0x81]) {
      expect(
        () => _prepareRawV2(
          outputs: [
            (script: _p2wpkhScript(_expectedAddress), value: 50000),
            (script: [0x6a, 0x01, byte], value: 0),
            (script: _p2wpkhScript(_ownAddress), value: 49000),
          ],
          expectedAddress: _expectedAddress,
          expectedAmount: 50000,
        ),
        _psbtError("non-minimal push"),
      );
    }
  });

  test("rejects another address-less script", () {
    expect(
      () => _prepareRawV2(
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: const [0x6b], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("is not the expected deposit or wallet change"),
    );
  });

  test("rejects an OP_RETURN output without a deposit output", () {
    expect(
      () => _prepareRawV2(
        outputs: [
          (script: [0x6a, 0x02, 0x11, 0x22], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("no expected deposit output"),
    );
  });

  test("rejects a foreign extra output next to a valid OP_RETURN", () {
    expect(
      () => _prepareRawV2(
        inputValue: 101000,
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: [0x6a, 0x02, 0x11, 0x22], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
          (script: _p2wpkhScript(_extraAddress), value: 1000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("is not the expected deposit or wallet change"),
    );
  });

  test("rejects a fee above the limit when an OP_RETURN output is present", () {
    expect(
      () => _prepareRawV2(
        inputValue: 120000,
        outputs: [
          (script: _p2wpkhScript(_expectedAddress), value: 50000),
          (script: [0x6a, 0x02, 0x11, 0x22], value: 0),
          (script: _p2wpkhScript(_ownAddress), value: 49000),
        ],
        expectedAddress: _expectedAddress,
        expectedAmount: 50000,
      ),
      _psbtError("fee exceeds the allowed maximum"),
    );
  });

  test("wallet method returns a pending transaction with fee, id and broadcast", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final originalFrozenStore = FrozenCoinsStore.instance;
    FrozenCoinsStore.instance = _FakeFrozenCoinsStore();
    addTearDown(() => FrozenCoinsStore.instance = originalFrozenStore);

    final fixture = _Fixture();
    final wallet = _wallet();
    final record = BitcoinAddressRecord(
      _ownAddress,
      index: 0,
      type: SegwitAddresType.p2wpkh,
      network: BitcoinNetwork.mainnet,
    );
    wallet.unspentCoins = [
      BitcoinUnspent(record, fixture.previousTx.txId(), 100000, 0),
    ];
    final client = _FakeElectrumClient();
    wallet.electrumClient = client;

    final pending = await wallet.signAndPrepareExternalPsbt(
      fixture.psbtHex,
      expectedAddress: _expectedAddress,
      expectedAmount: Money.fromInt(50000, CryptoCurrency.btc),
    );

    final tx = BtcTransaction.fromRaw(pending.hex);
    expect(pending.id, tx.txId());
    expect(pending.fee, Money.fromInt(1000, CryptoCurrency.btc));
    expect(pending.amount, Money.fromInt(50000, CryptoCurrency.btc));
    expect(tx.outputs.first.amount, BigInt.from(50000));
    expect(tx.inputs.single.txId, fixture.previousTx.txId());

    await pending.commit();
    expect(client.broadcasted, pending.hex);
    expect(wallet.transactionHistory.transactions.keys, contains(pending.id));
    expect(wallet.unspentCoins, isEmpty);
  });

  test("wallet method refuses a coin that is not in the coin selection", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final originalFrozenStore = FrozenCoinsStore.instance;
    FrozenCoinsStore.instance = _FakeFrozenCoinsStore();
    addTearDown(() => FrozenCoinsStore.instance = originalFrozenStore);

    final fixture = _Fixture();
    final wallet = _wallet();
    final record = BitcoinAddressRecord(
      _ownAddress,
      index: 0,
      type: SegwitAddresType.p2wpkh,
      network: BitcoinNetwork.mainnet,
    );
    final coin = BitcoinUnspent(record, fixture.previousTx.txId(), 100000, 0);
    wallet.unspentCoins = [coin];

    Future<void> prepare(CoinSelection selection) => wallet.signAndPrepareExternalPsbt(
      fixture.psbtHex,
      expectedAddress: _expectedAddress,
      expectedAmount: Money.fromInt(50000, CryptoCurrency.btc),
      coinSelection: selection,
    );

    await expectLater(
      prepare(SpecificCoinSelection(["another-coin:0"])),
      _psbtError("does not match a wallet UTXO"),
    );
    await prepare(SpecificCoinSelection([coin.id]));
  });

  test("wallet method rejects testnet and hardware wallets", () async {
    final fixture = _Fixture();
    final testnet = _wallet(network: BitcoinNetwork.testnet);
    expect(
      () => testnet.signAndPrepareExternalPsbt(
        fixture.psbtHex,
        expectedAddress: _expectedAddress,
        expectedAmount: Money.fromInt(50000, CryptoCurrency.btc),
      ),
      throwsA(isA<TransactionGenerationException>()),
    );

    final hardware = _wallet();
    final originalFrozenStore = FrozenCoinsStore.instance;
    FrozenCoinsStore.instance = _FakeFrozenCoinsStore();
    addTearDown(() => FrozenCoinsStore.instance = originalFrozenStore);
    hardware.walletInfo.hardwareWalletType = HardwareWalletType.ledger;
    expect(
      () => hardware.signAndPrepareExternalPsbt(
        fixture.psbtHex,
        expectedAddress: _expectedAddress,
        expectedAmount: Money.fromInt(50000, CryptoCurrency.btc),
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
  });
}
