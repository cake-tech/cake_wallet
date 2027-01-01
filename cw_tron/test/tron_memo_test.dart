import "dart:convert";

import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_tron/tron_client.dart";
import "package:flutter_test/flutter_test.dart";
import "package:on_chain/on_chain.dart";

final _ownerKey = TronPrivateKey.fromBytes(List<int>.generate(32, (i) => i + 1));
final _receiverKey = TronPrivateKey.fromBytes(List<int>.generate(32, (i) => i + 2));
final _owner = _ownerKey.publicKey().toAddress();
final _receiver = _receiverKey.publicKey().toAddress();
const _refBlockBytes = [0x12, 0x34];
const _refBlockHash = [1, 2, 3, 4, 5, 6, 7, 8];
final _expiration = BigInt.from(1800000000000);
final _timestamp = BigInt.from(1700000000000);
final _amount = Money.fromInt(1000000, CryptoCurrency.trx);

class _FakeTronService with TronServiceProvider {
  @override
  String get url => "http://offline.invalid";

  @override
  Future<Map<String, dynamic>> get(TronRequestDetails params, [Duration? timeout]) async {
    if (params.method.uri == "wallet/getchainparameters") {
      return {
        "chainParameter": [
          {"key": "getTransactionFee", "value": 1000},
          {"key": "getEnergyFee", "value": 210},
          {"key": "getMemoFee", "value": 1000000},
        ],
      };
    }
    throw StateError("Unexpected GET ${params.method.uri}");
  }

  @override
  Future<Map<String, dynamic>> post(TronRequestDetails params, [Duration? timeout]) async {
    if (params.method.uri == "wallet/getaccountresource") {
      return {
        "freeNetLimit": 100000,
        "freeNetUsed": 0,
        "NetLimit": 0,
        "NetUsed": 0,
        "EnergyUsed": 0,
        "EnergyLimit": 0,
        "tronPowerUsed": 0,
        "tronPowerLimit": 0,
      };
    }
    throw StateError("Unexpected POST ${params.method.uri}");
  }
}

TronClient _client() => TronClient();

TronClient _offlineFeeClient() => TronClient(provider: TronProvider(_FakeTronService()));

TransactionRaw _buildRaw(TronClient client, {String? memo}) => client.buildNativeTransactionRaw(
      ownerAddress: _owner,
      receiverAddress: _receiver,
      amount: _amount,
      refBlockBytes: _refBlockBytes,
      refBlockHash: _refBlockHash,
      expiration: _expiration,
      timestamp: _timestamp,
      memo: memo,
    );

void main() {
  group("native TRX memo", () {
    test("sets raw_data.data to exact UTF-8 bytes, including hex-looking memos", () {
      for (final memo in [
        "=:ETH.ETH:0x1111111111111111111111111111111111111111:0/1/0",
        "1234",
        "é漢",
      ]) {
        final raw = _buildRaw(_client(), memo: memo);

        expect(raw.data, utf8.encode(memo));
        expect(TransactionRaw.deserialize(raw.toBuffer()).data, utf8.encode(memo));
      }
    });

    test("keeps the transfer contract amount and recipient exact", () {
      final raw = _buildRaw(_client(), memo: "1234");
      final contract = TransferContract.deserialize(
        (raw.contract.single.parameter.value as TransferContract).toBuffer(),
      );

      expect(contract.amount, _amount.amount);
      expect(contract.ownerAddress.toAddress(), _owner.toAddress());
      expect(contract.toAddress.toAddress(), _receiver.toAddress());
    });

    test("omitting or clearing the memo leaves the transaction unchanged", () {
      final expected = TransactionRaw(
        refBlockBytes: _refBlockBytes,
        refBlockHash: _refBlockHash,
        expiration: _expiration,
        contract: [
          TransactionContract(
            type: TransactionContractType.transferContract,
            parameter: Any(
              typeUrl: TransferContract(
                ownerAddress: _owner,
                toAddress: _receiver,
                amount: _amount.amount,
              ).typeURL,
              value: TransferContract(
                ownerAddress: _owner,
                toAddress: _receiver,
                amount: _amount.amount,
              ),
            ),
          ),
        ],
        timestamp: _timestamp,
      );

      for (final memo in [null, ""]) {
        final raw = _buildRaw(_client(), memo: memo);
        expect(raw.data, isNull);
        expect(raw.toBuffer(), expected.toBuffer());
        expect(raw.txID, expected.txID);
      }
    });

    test("fee estimate includes memoFee only when a memo is set", () async {
      final client = _offlineFeeClient();
      final withoutMemo = await client.getFeeEstimate(
        _buildRaw(client),
        _owner,
        _receiver,
      );
      final withMemo = await client.getFeeEstimate(
        _buildRaw(client, memo: "1234"),
        _owner,
        _receiver,
      );

      expect(withoutMemo.estimatedBurn, 0);
      expect(withMemo.estimatedBurn, 1000000);
      expect(withMemo.feeLimit, withoutMemo.feeLimit);
    });
  });
}
