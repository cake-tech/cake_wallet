import "dart:convert";
import "dart:io";

import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/node.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:cw_core/wallet_type.dart";
import "package:cw_tron/pending_tron_transaction.dart";
import "package:cw_tron/tron_client.dart";
import "package:flutter_test/flutter_test.dart";
import "package:on_chain/on_chain.dart";

void main() {
  const receiver = "TFGDbUyP8xez44C76fin3bn3Ss6jugoUwJ";
  const activationFee = 1000000;
  const activationBandwidthFee = 100000;
  final privateKey = TronPrivateKey("01" * 32);

  late HttpServer node;
  late TronClient client;
  late bool isReceiverActive;
  late Map<String, int> resources;
  late Map<String, Map<String, dynamic>> errors;

  setUp(() async {
    CakeTor.instance = CakeTorDisabled();
    isReceiverActive = true;
    resources = {"freeNetLimit": 600};
    errors = {};

    node = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    node.listen((request) async {
      final method = request.uri.pathSegments.last;
      final answer = errors[method] ??
          switch (method) {
            "getchainparameters" => {
                "chainParameter": [
                  {"key": "getTransactionFee", "value": 1000},
                  {"key": "getEnergyFee", "value": 100},
                  {"key": "getCreateAccountFee", "value": activationBandwidthFee},
                  {"key": "getCreateNewAccountFeeInSystemContract", "value": activationFee},
                  {"key": "getMemoFee", "value": 1000000},
                ],
              },
            "getaccountresource" => resources,
            "getaccount" => isReceiverActive
                ? {"account_name": "CreatedByContract", "type": "Contract", "address": receiver}
                : <String, dynamic>{},
            "getnowblock" => {
                "blockID": "0000000005531da4f1d3a1a5cbb0b7a1f1d3a1a5cbb0b7a1f1d3a1a5cbb0b7a1",
                "block_header": {
                  "raw_data": {
                    "number": 89333156,
                    "txTrieRoot": "00" * 32,
                    "witness_address": "41" + "11" * 20,
                    "parentHash": "00" * 32,
                    "version": 34,
                    "timestamp": 1798674000000,
                  },
                  "witness_signature": "00" * 65,
                },
              },
            _ => throw StateError("Unexpected request ${request.uri}"),
          };
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(answer));
      await request.response.close();
    });

    client = TronClient();
    client.connect(Node(uri: "127.0.0.1:${node.port}", type: WalletType.tron, useSSL: false));
  });

  tearDown(() => node.close(force: true));

  Future<PendingTronTransaction> sign({
    required int amount,
    required int balance,
    bool sendAll = false,
  }) =>
      client.signTransaction(
        ownerPrivKey: privateKey,
        toAddress: receiver,
        amount: Money.fromInt(amount, CryptoCurrency.trx),
        tronBalance: BigInt.from(balance),
        sendAll: sendAll,
      );

  int inSun(Money money) => money.amount.toInt();

  test("a new receiver costs the activation fee, which free bandwidth does not lower", () async {
    isReceiverActive = false;

    final pending = await sign(amount: 5000000, balance: 10000000);

    expect(inSun(pending.fee), activationFee + activationBandwidthFee);
  });

  test("staked bandwidth pays the bandwidth part of the activation", () async {
    isReceiverActive = false;
    resources = {"freeNetLimit": 600, "NetLimit": 1000};

    final pending = await sign(amount: 5000000, balance: 10000000);

    expect(inSun(pending.fee), activationFee);
  });

  test("send all leaves the activation fee in the wallet", () async {
    isReceiverActive = false;

    final pending = await sign(amount: 10000000, balance: 10000000, sendAll: true);

    expect(inSun(pending.amount), 10000000 - activationFee - activationBandwidthFee);
  });

  test("send all empties the wallet when free bandwidth covers the transfer", () async {
    final pending = await sign(amount: 10000000, balance: 10000000, sendAll: true);

    expect(inSun(pending.amount), 10000000);
  });

  test("staked and free bandwidth are not added together", () async {
    resources = {"freeNetLimit": 600, "freeNetUsed": 400, "NetLimit": 200};

    final pending = await sign(amount: 10000000, balance: 10000000, sendAll: true);

    final burned = 10000000 - inSun(pending.amount);
    expect(burned, inInclusiveRange(260000, 280000));
    expect(inSun(pending.fee), burned);
  });

  test("an amount that leaves nothing for the activation is refused before signing", () async {
    isReceiverActive = false;

    await expectLater(
      sign(amount: 9500000, balance: 10000000),
      throwsA(isA<TransactionGenerationException>()),
    );
  });

  test("an error answer is not taken for an existing receiver", () async {
    errors["getaccount"] = {"Error": "request rate exceeded"};

    await expectLater(
      sign(amount: 5000000, balance: 10000000),
      throwsA(isA<ServerResponseException>()),
    );
  });

  test("an activation without a fee estimate is not signed with a guessed fee", () async {
    isReceiverActive = false;
    errors["getchainparameters"] = {"Error": "request rate exceeded"};

    await expectLater(sign(amount: 5000000, balance: 10000000), throwsA(anything));
  });
}
