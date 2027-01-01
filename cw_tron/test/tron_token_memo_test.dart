import "dart:convert";
import "dart:typed_data";

import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/tron_token.dart";
import "package:cw_tron/pending_tron_transaction.dart";
import "package:cw_tron/tron_abi.dart";
import "package:cw_tron/tron_client.dart";
import "package:flutter_test/flutter_test.dart";
import "package:on_chain/on_chain.dart";

final _ownerKey = TronPrivateKey.fromBytes(List<int>.generate(32, (i) => i + 1));
final _owner = _ownerKey.publicKey().toAddress();
const _vaultAddress = "TZ1v8PS4QQbWnbWT7UeVzJ23A6sX7gjxfr";
final _vault = TronAddress(_vaultAddress);
const _usdtContract = "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t";
const _swapMemo = "=:s:0x538e78C80b9f0D636CdF3e3D4f9f5Da4477CD969::gp:0";
const _refBlockBytes = [0x12, 0x34];
const _refBlockHash = [1, 2, 3, 4, 5, 6, 7, 8];
final _expiration = BigInt.from(1800000000000);
final _timestamp = BigInt.from(1700000000000);

final _usdt = TronToken(
  name: "Tether USD",
  symbol: "USDT",
  contractAddress: _usdtContract,
  decimal: 6,
);
final _tokenAmount = Money.fromInt(30000000, _usdt);

const _energyPrice = 100;
const _bandwidthPrice = 1000;
const _memoFee = 1000000;
const _vaultEnergyUsed = 64285;
const _noUsdtEnergyUsed = 130285;

int _feeLimit(int energyUsed) => energyUsed * _energyPrice * 120 ~/ 100;

String _transferCallData(TronAddress recipient, BigInt amount) {
  final contract = ContractABI.fromJson(trc20Abi, isTron: true);
  return contract.functionFromName("transfer").encodeHex([recipient, amount]);
}

TransactionRaw _rawTokenTransaction() {
  final call = TriggerSmartContract(
    ownerAddress: _owner,
    contractAddress: TronAddress(_usdtContract),
    data: BytesUtils.fromHexString(_transferCallData(_vault, _tokenAmount.amount)),
  );
  return TransactionRaw(
    refBlockBytes: _refBlockBytes,
    refBlockHash: _refBlockHash,
    expiration: _expiration,
    timestamp: _timestamp,
    contract: [
      TransactionContract(
        type: TransactionContractType.triggerSmartContract,
        parameter: Any(typeUrl: call.typeURL, value: call),
      ),
    ],
  );
}

TransactionRaw _rawWithMemo(String? memo) {
  final raw = _rawTokenTransaction();
  return memo != null && memo.isNotEmpty ? raw.copyWith(data: utf8.encode(memo)) : raw;
}

TransactionRaw _expectedFinalRaw({String? memo, int energyUsed = _vaultEnergyUsed}) =>
    _rawWithMemo(memo).copyWith(feeLimit: BigInt.from(_feeLimit(energyUsed)));

int _neededBandwidth(TransactionRaw raw) =>
    Transaction(rawData: raw, signature: [Uint8List(65)]).length + 64;

int _expectedBurn({
  required String? memo,
  required int energyUsed,
  required bool freeBandwidth,
}) {
  final raw = _rawWithMemo(memo);
  final bandwidth = freeBandwidth ? 0 : _neededBandwidth(raw);
  return energyUsed * _energyPrice +
      bandwidth * _bandwidthPrice +
      (raw.data != null ? _memoFee : 0);
}

enum _TriggerMode { success, error, missingEnergy }

class _FakeTronService with TronServiceProvider {
  _FakeTronService({
    this.energyUsed = _vaultEnergyUsed,
    this.freeNetLimit = 0,
    this.triggerMode = _TriggerMode.success,
  });

  final int energyUsed;
  final int freeNetLimit;
  final _TriggerMode triggerMode;

  Map<String, dynamic>? triggerRequest;
  String? broadcastTransactionHex;

  @override
  String get url => "http://offline.invalid";

  @override
  Future<Map<String, dynamic>> get(TronRequestDetails params, [Duration? timeout]) async {
    if (params.method.uri == "wallet/getchainparameters") {
      return {
        "chainParameter": [
          {"key": "getTransactionFee", "value": _bandwidthPrice},
          {"key": "getEnergyFee", "value": _energyPrice},
          {"key": "getMemoFee", "value": _memoFee},
        ],
      };
    }
    throw StateError("Unexpected GET ${params.method.uri}");
  }

  @override
  Future<Map<String, dynamic>> post(TronRequestDetails params, [Duration? timeout]) async {
    switch (params.method.uri) {
      case "wallet/triggerconstantcontract":
        triggerRequest = jsonDecode(params.params) as Map<String, dynamic>;
        if (triggerMode == _TriggerMode.error) {
          return {
            "result": {"result": false, "message": "contract validate error: insufficient balance"},
            "transaction": {
              "ret": [<String, dynamic>{}],
              "raw_data": _rawTokenTransaction().toJson(),
            },
          };
        }
        final response = <String, dynamic>{
          "result": {"result": true},
          "transaction": {
            "ret": [<String, dynamic>{}],
            "raw_data": _rawTokenTransaction().toJson(),
          },
        };
        if (triggerMode != _TriggerMode.missingEnergy) {
          response["energy_used"] = energyUsed;
        }
        return response;
      case "wallet/getaccountresource":
        return {
          "freeNetLimit": freeNetLimit,
          "freeNetUsed": 0,
          "NetLimit": 0,
          "NetUsed": 0,
          "EnergyUsed": 0,
          "EnergyLimit": 0,
          "tronPowerUsed": 0,
          "tronPowerLimit": 0,
        };
      case "wallet/broadcasthex":
        final request = jsonDecode(params.params) as Map<String, dynamic>;
        broadcastTransactionHex = request["transaction"] as String;
        return {"result": true, "txid": "broadcast-txid"};
      default:
        throw StateError("Unexpected POST ${params.method.uri}");
    }
  }
}

({int value, int next}) _readVarint(List<int> bytes, int start) {
  var result = 0;
  var shift = 0;
  var index = start;
  while (true) {
    final byte = bytes[index++];
    result |= (byte & 0x7f) << shift;
    if ((byte & 0x80) == 0) {
      return (value: result, next: index);
    }
    shift += 7;
  }
}

class _PbField {
  const _PbField({required this.number, required this.wire, this.bytes, this.integer});
  final int number;
  final int wire;
  final List<int>? bytes;
  final int? integer;
}

List<_PbField> _pbFields(List<int> bytes) {
  final fields = <_PbField>[];
  var index = 0;
  while (index < bytes.length) {
    final tag = _readVarint(bytes, index);
    index = tag.next;
    final number = tag.value >> 3;
    final wire = tag.value & 7;
    if (wire == 2) {
      final length = _readVarint(bytes, index);
      index = length.next;
      fields.add(_PbField(number: number, wire: wire, bytes: bytes.sublist(index, index + length.value)));
      index += length.value;
    } else if (wire == 0) {
      final value = _readVarint(bytes, index);
      index = value.next;
      fields.add(_PbField(number: number, wire: wire, integer: value.value));
    } else {
      throw StateError("Unexpected protobuf wire type $wire");
    }
  }
  return fields;
}

List<int>? _pbBytes(List<int> bytes, int number) =>
    _pbFields(bytes).where((field) => field.number == number && field.wire == 2).firstOrNull?.bytes;

int? _pbInt(List<int> bytes, int number) =>
    _pbFields(bytes).where((field) => field.number == number && field.wire == 0).firstOrNull?.integer;

List<int> _rawDataBytes(List<int> signedTransactionBytes) {
  final raw = _pbBytes(signedTransactionBytes, 1);
  if (raw == null) {
    throw StateError("Transaction has no raw_data");
  }
  return raw;
}

Future<({PendingTronTransaction pending, List<int> rawBytes, _FakeTronService service})> _signToken({
  String? memo,
  _FakeTronService? service,
  BigInt? tronBalance,
}) async {
  final fake = service ?? _FakeTronService();
  final client = TronClient(provider: TronProvider(fake));
  final pending = await client.signTransaction(
    ownerPrivKey: _ownerKey,
    toAddress: _vaultAddress,
    amount: _tokenAmount,
    tronBalance: tronBalance ?? BigInt.from(100000000),
    sendAll: false,
    memo: memo,
  );
  await pending.commit();
  expect(fake.broadcastTransactionHex, isNotNull);
  final rawBytes = _rawDataBytes(BytesUtils.fromHexString(fake.broadcastTransactionHex!));
  return (pending: pending, rawBytes: rawBytes, service: fake);
}

void main() {
  group("TRC-20 memo transaction", () {
    test("sets exact UTF-8 data and leaves the token transfer contract unchanged", () async {
      for (final memo in [_swapMemo, "1234", "é漢"]) {
        final result = await _signToken(memo: memo);

        expect(_pbBytes(result.rawBytes, 10), utf8.encode(memo));
        expect(
          result.rawBytes,
          _rawWithMemo(memo).copyWith(feeLimit: BigInt.from(_feeLimit(_vaultEnergyUsed))).toBuffer(),
        );

        final contractBytes = _pbBytes(result.rawBytes, 11)!;
        final contract = TransactionContract.deserialize(contractBytes);
        final trigger = TriggerSmartContract.deserialize(
          (contract.parameter.value as TriggerSmartContract).toBuffer(),
        );
        expect(trigger.ownerAddress.toAddress(), _owner.toAddress());
        expect(trigger.contractAddress.toAddress(), TronAddress(_usdtContract).toAddress());
        expect(trigger.data, BytesUtils.fromHexString(_transferCallData(_vault, _tokenAmount.amount)));

        final request = result.service.triggerRequest!;
        expect(request["contract_address"], _usdtContract);
        expect(request["data"], _transferCallData(_vault, _tokenAmount.amount));
      }
    });

    test("omitting or clearing the memo keeps the old raw transaction bytes", () async {
      const expectedNoMemoHex = "0a021234220801020304050607084080a0f1c2b1345aae01081f12a9010a31747970652e676f6f676c65617069732e636f6d2f70726f746f636f6c2e54726967676572536d617274436f6e747261637412740a15416370ef2f4db3611d657b90667de398a2cc2a370c121541a614f803b6fd780986a42c78ec9c7f77e6ded13c2244a9059cbb000000000000000000000000fcce0e356a4bdf657c1a62c343bf965b039e517b0000000000000000000000000000000000000000000000000000000001c9c3807080d095ffbc31900198ebd603";

      for (final memo in [null, ""]) {
        final result = await _signToken(memo: memo);

        expect(_pbBytes(result.rawBytes, 10), isNull);
        expect(_pbInt(result.rawBytes, 18), _feeLimit(_vaultEnergyUsed));
        expect(BytesUtils.toHexString(result.rawBytes), expectedNoMemoHex);
      }
    });

    test("transaction ID and signature cover the final raw data with memo and fee limit", () async {
      final result = await _signToken(memo: _swapMemo);
      final expected = _expectedFinalRaw(memo: _swapMemo);
      final digest = QuickCrypto.sha256Hash(result.rawBytes);

      expect(result.rawBytes, expected.toBuffer());
      expect(result.pending.id, BytesUtils.toHexString(digest));
      expect(result.pending.id, BytesUtils.toHexString(QuickCrypto.sha256Hash(expected.toBuffer())));
      final verifier = TronVerifier.fromKeyBytes(_ownerKey.publicKey().toBytes());
      expect(result.pending.signedTransaction, hasLength(65));
      expect(verifier.verify(digest, result.pending.signedTransaction.sublist(0, 64)), isTrue);
    });

    test("fee includes the memo fee and extra bandwidth when bandwidth is burned", () async {
      final withoutMemo = await _signToken(memo: null);
      final withMemo = await _signToken(memo: _swapMemo);

      final expectedWithout = _expectedBurn(
        memo: null,
        energyUsed: _vaultEnergyUsed,
        freeBandwidth: false,
      );
      final expectedWith = _expectedBurn(
        memo: _swapMemo,
        energyUsed: _vaultEnergyUsed,
        freeBandwidth: false,
      );
      expect(withoutMemo.pending.fee.amount, BigInt.from(expectedWithout));
      expect(withMemo.pending.fee.amount, BigInt.from(expectedWith));
      expect(
        withMemo.pending.fee.amount - withoutMemo.pending.fee.amount,
        BigInt.from(_memoFee + (_neededBandwidth(_rawWithMemo(_swapMemo)) - _neededBandwidth(_rawWithMemo(null))) * _bandwidthPrice),
      );
      expect(_pbInt(withMemo.rawBytes, 18), _feeLimit(_vaultEnergyUsed));
    });

    test("free bandwidth leaves only energy plus memo fee", () async {
      final withoutMemo = await _signToken(memo: null, service: _FakeTronService(freeNetLimit: 100000));
      final withMemo = await _signToken(memo: _swapMemo, service: _FakeTronService(freeNetLimit: 100000));

      expect(withoutMemo.pending.fee.amount, BigInt.from(_expectedBurn(memo: null, energyUsed: _vaultEnergyUsed, freeBandwidth: true)));
      expect(withMemo.pending.fee.amount, BigInt.from(_expectedBurn(memo: _swapMemo, energyUsed: _vaultEnergyUsed, freeBandwidth: true)));
      expect(withMemo.pending.fee.amount - withoutMemo.pending.fee.amount, BigInt.from(_memoFee));
      expect(_pbInt(withMemo.rawBytes, 18), _feeLimit(_vaultEnergyUsed));
    });

    test("fee limit follows energy only for both recipient energy profiles", () async {
      for (final energyUsed in [_vaultEnergyUsed, _noUsdtEnergyUsed]) {
        final result = await _signToken(
          memo: _swapMemo,
          service: _FakeTronService(energyUsed: energyUsed),
        );
        expect(_pbInt(result.rawBytes, 18), _feeLimit(energyUsed));
        expect(
          _pbInt(result.rawBytes, 18),
          energyUsed * _energyPrice * 120 ~/ 100,
        );
      }
    });

    test("balance check covers memo fee and bandwidth, refusing one sun short", () async {
      final expectedFee = _expectedBurn(
        memo: _swapMemo,
        energyUsed: _vaultEnergyUsed,
        freeBandwidth: false,
      );
      final shortService = _FakeTronService();
      await expectLater(
        _signToken(
          memo: _swapMemo,
          service: shortService,
          tronBalance: BigInt.from(expectedFee - 1),
        ),
        throwsA(
          isA<TransactionGenerationException>().having(
            (e) => e.message,
            "message",
            contains("enough TRX"),
          ),
        ),
      );
      expect(shortService.broadcastTransactionHex, isNull);

      final exactService = _FakeTronService();
      final result = await _signToken(
        memo: _swapMemo,
        service: exactService,
        tronBalance: BigInt.from(expectedFee),
      );
      expect(result.pending.fee.amount, BigInt.from(expectedFee));
    });

    test("failed energy estimate with a memo is refused", () async {
      final service = _FakeTronService(triggerMode: _TriggerMode.error);
      await expectLater(
        _signToken(memo: _swapMemo, service: service),
        throwsA(isA<TransactionGenerationException>()),
      );
      expect(service.broadcastTransactionHex, isNull);
    });

    test("missing energy estimate with a memo is refused", () async {
      final service = _FakeTronService(triggerMode: _TriggerMode.missingEnergy);
      await expectLater(
        _signToken(memo: _swapMemo, service: service),
        throwsA(
          isA<TransactionGenerationException>().having(
            (e) => e.message,
            "message",
            contains("Could not estimate the energy"),
          ),
        ),
      );
      expect(service.broadcastTransactionHex, isNull);
    });
  });
}
