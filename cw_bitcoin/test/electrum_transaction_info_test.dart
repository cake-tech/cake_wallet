import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

P2wpkhAddress _address(int seed) =>
    ECPrivate.fromBytes(List<int>.filled(32, seed)).getPublic().toP2wpkhAddress();

final _receive = _address(1);
final _change = _address(2);
final _otherAccount = _address(3);
final _external = _address(4);

final _own = {_text(_receive), _text(_change)};

String _text(P2wpkhAddress address) => address.toAddress(BitcoinNetwork.mainnet);

TxOutput _output(P2wpkhAddress address, int amount) =>
    TxOutput(amount: BigInt.from(amount), scriptPubKey: address.toScriptPubKey());

final _opReturn = TxOutput(
  amount: BigInt.zero,
  scriptPubKey: Script(script: ["OP_RETURN", "68656c6c6f"]),
);

ElectrumTransactionInfo _info({
  required P2wpkhAddress from,
  required List<TxOutput> outputs,
  required Set<String> addresses,
  bool isInputKnown = true,
}) {
  final funding = BtcTransaction(
    inputs: [TxInput(txId: "11" * 32, txIndex: 0)],
    outputs: [_output(from, 100000)],
  );

  return ElectrumTransactionInfo.fromElectrumBundle(
    ElectrumTransactionBundle(
      BtcTransaction(
        inputs: [TxInput(txId: funding.txId(), txIndex: 0)],
        outputs: outputs,
      ),
      ins: [if (isInputKnown) funding else null],
      confirmations: 1,
    ),
    WalletType.bitcoin,
    BitcoinNetwork.mainnet,
    addresses: addresses,
  );
}

void main() {
  group("self transfer", () {
    test("is outgoing and shows the fee as its amount", () {
      final info = _info(
        from: _receive,
        outputs: [_output(_receive, 60000), _output(_change, 39000)],
        addresses: _own,
      );

      expect(info.additionalInfo["isSelfSend"], isTrue);
      expect(info.direction, TransactionDirection.outgoing);
      expect(info.amount.amount.toInt(), 1000);
      expect(info.fee!.amount.toInt(), 1000);
    });

    test("is detected when it carries an OP_RETURN output", () {
      final info = _info(
        from: _receive,
        outputs: [_output(_change, 99000), _opReturn],
        addresses: _own,
      );

      expect(info.additionalInfo["isSelfSend"], isTrue);
      expect(info.direction, TransactionDirection.outgoing);
      expect(info.amount.amount.toInt(), 1000);
    });

    test("is not assumed when an input is unknown", () {
      final info = _info(
        from: _receive,
        outputs: [_output(_change, 99000)],
        addresses: _own,
        isInputKnown: false,
      );

      expect(info.additionalInfo.containsKey("isSelfSend"), isFalse);
    });
  });

  group("external receive", () {
    test("stays incoming when every output is the wallet's", () {
      final info = _info(
        from: _external,
        outputs: [_output(_receive, 99000)],
        addresses: _own,
      );

      expect(info.additionalInfo.containsKey("isSelfSend"), isFalse);
      expect(info.direction, TransactionDirection.incoming);
      expect(info.amount.amount.toInt(), 99000);
    });

    test("stays incoming with an OP_RETURN output", () {
      final info = _info(
        from: _external,
        outputs: [_output(_receive, 99000), _opReturn],
        addresses: _own,
      );

      expect(info.additionalInfo.containsKey("isSelfSend"), isFalse);
      expect(info.direction, TransactionDirection.incoming);
      expect(info.amount.amount.toInt(), 99000);
    });
  });

  group("transfer between two accounts", () {
    final outputs = [_output(_otherAccount, 30000), _output(_change, 69000)];

    test("is outgoing for the sending account", () {
      final info = _info(from: _receive, outputs: outputs, addresses: _own);

      expect(info.additionalInfo.containsKey("isSelfSend"), isFalse);
      expect(info.direction, TransactionDirection.outgoing);
      expect(info.amount.amount.toInt(), 30000);
    });

    test("is incoming for the receiving account", () {
      final info = _info(from: _receive, outputs: outputs, addresses: {_text(_otherAccount)});

      expect(info.additionalInfo.containsKey("isSelfSend"), isFalse);
      expect(info.direction, TransactionDirection.incoming);
      expect(info.amount.amount.toInt(), 30000);
    });
  });
}
