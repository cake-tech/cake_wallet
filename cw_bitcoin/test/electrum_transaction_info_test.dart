import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/crypto_currency.dart";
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

final _token = BitcoinCashToken(name: "Test USD", symbol: "TUSD", category: "ab" * 32, decimal: 2);
final _otherToken = BitcoinCashToken(name: "Other", symbol: "OTH", category: "cd" * 32, decimal: 0);

P2pkhAddress _cashAddress(int seed) =>
    ECPrivate.fromBytes(List<int>.filled(32, seed)).getPublic().toP2pkhAddress();

String _cashText(P2pkhAddress address) => address.toAddress(BitcoinCashNetwork.mainnet);

TxOutput _cashOutput(
  P2pkhAddress address,
  int value, {
  BitcoinCashToken? token,
  int? amount,
  bool hasNFT = false,
}) =>
    TxOutput(
      amount: BigInt.from(value),
      scriptPubKey: address.toScriptPubKey(),
      cashToken: token == null
          ? null
          : CashToken(
              category: token.category,
              amount: BigInt.from(amount!),
              bitfield: CashTokenUtils.buildBitfield(
                hasAmount: true,
                hasNFT: hasNFT,
                capability: hasNFT ? CashTokenCapability.noCapability : null,
              ),
            ),
    );

ElectrumTransactionInfo _cashInfo({
  required List<TxOutput> spent,
  required List<TxOutput> outputs,
  List<BitcoinCashToken>? tokens,
  bool isInputKnown = true,
}) {
  final funding = BtcTransaction(
    inputs: [TxInput(txId: "11" * 32, txIndex: 0)],
    outputs: spent,
  );

  return ElectrumTransactionInfo.fromElectrumBundle(
    ElectrumTransactionBundle(
      BtcTransaction(
        inputs: [
          for (var i = 0; i < spent.length; i++) TxInput(txId: funding.txId(), txIndex: i),
        ],
        outputs: outputs,
      ),
      ins: [for (final _ in spent) isInputKnown ? funding : null],
      confirmations: 1,
    ),
    WalletType.bitcoinCash,
    BitcoinCashNetwork.mainnet,
    addresses: {_cashText(_cashAddress(1)), _cashText(_cashAddress(2))},
    tokens: tokens ?? [_token],
  );
}

void main() {
  group("CashTokens", () {
    final own = _cashAddress(1);
    final change = _cashAddress(2);
    final external = _cashAddress(4);

    final payment = [
      _cashOutput(external, 1000, token: _token, amount: 60),
      _cashOutput(change, 1000, token: _token, amount: 40),
      _cashOutput(change, 97500),
    ];
    final spent = [_cashOutput(own, 1000, token: _token, amount: 100), _cashOutput(own, 99000)];

    test("sent show the amount of the token and the fee in BCH", () {
      final info = _cashInfo(spent: spent, outputs: payment);

      expect(info.direction, TransactionDirection.outgoing);
      expect(info.amount, Money.fromInt(60, _token));
      expect(info.fee, Money.fromInt(500, CryptoCurrency.bch));
    });

    test("received show the amount of the token", () {
      final info = _cashInfo(
        spent: [
          _cashOutput(external, 1000, token: _token, amount: 100),
          _cashOutput(external, 99000),
        ],
        outputs: [
          _cashOutput(own, 1000, token: _token, amount: 60),
          _cashOutput(external, 1000, token: _token, amount: 40),
          _cashOutput(external, 97500),
        ],
      );

      expect(info.direction, TransactionDirection.incoming);
      expect(info.amount, Money.fromInt(60, _token));
    });

    test("from a swap are not taken for a payjoin, which counts in satoshis", () {
      ElectrumTransactionInfo swap(List<BitcoinCashToken> tokens) => _cashInfo(
            spent: [
              _cashOutput(external, 1000, token: _token, amount: 60),
              _cashOutput(own, 99000),
            ],
            outputs: [
              _cashOutput(external, 50000),
              _cashOutput(own, 1000, token: _token, amount: 60),
              _cashOutput(change, 48500),
            ],
            tokens: tokens,
          );

      final info = swap([_token]);
      expect(info.direction, TransactionDirection.incoming);
      expect(info.amount, Money.fromInt(60, _token));
      expect(info.additionalInfo.keys, ["hasMissingInputTx"]);
      expect(swap([_otherToken]).additionalInfo["pjNetFlow"], -49500);
    });

    test("that come with an NFT are not counted, like in the balance", () {
      final info = _cashInfo(
        spent: [_cashOutput(external, 100000)],
        outputs: [
          _cashOutput(own, 1000, token: _token, amount: 60),
          _cashOutput(own, 1000, token: _token, amount: 7, hasNFT: true),
          _cashOutput(external, 97500),
        ],
      );

      expect(info.amount, Money.fromInt(60, _token));
    });

    test("that the wallet doesn't list leave the transaction as it was", () {
      final info = _cashInfo(spent: spent, outputs: payment, tokens: [_otherToken]);

      expect(info.direction, TransactionDirection.outgoing);
      expect(info.amount.currency, CryptoCurrency.bch);
      expect(info.amount, _cashInfo(spent: spent, outputs: payment, tokens: []).amount);
    });

    test("that the wallet doesn't list are remembered by category", () {
      List<dynamic>? hidden(List<BitcoinCashToken> tokens) => _cashInfo(
            spent: [_cashOutput(external, 100000)],
            outputs: [
              _cashOutput(own, 1000, token: _token, amount: 60),
              _cashOutput(own, 1000, token: _otherToken, amount: 7),
              _cashOutput(external, 97500),
            ],
            tokens: tokens,
          ).additionalInfo["hiddenTokens"] as List<dynamic>?;

      expect(hidden([_token]), [_otherToken.category]);
      expect(hidden([_otherToken]), [_token.category]);
      expect(hidden([_token, _otherToken]), isNull);
    });

    test("are not counted when an input is unknown, only remembered", () {
      final info = _cashInfo(spent: spent, outputs: payment, isInputKnown: false);

      expect(info.amount.currency, CryptoCurrency.bch);
      expect(info.additionalInfo["hiddenTokens"], [_token.category]);
      expect(_cashInfo(spent: spent, outputs: payment).additionalInfo["hiddenTokens"], isNull);
    });

    test("that only change hands inside the wallet are a transfer in BCH", () {
      final info = _cashInfo(
        spent: spent,
        outputs: [
          _cashOutput(change, 1000, token: _token, amount: 100),
          _cashOutput(change, 98500),
        ],
      );

      expect(info.additionalInfo["isSelfSend"], isTrue);
      expect(info.amount, Money.fromInt(500, CryptoCurrency.bch));
    });

    test("survive saving the history", () {
      final info = _cashInfo(spent: spent, outputs: payment);
      final restored = ElectrumTransactionInfo.fromJson(info.toJson(), WalletType.bitcoinCash);

      expect(restored.amount, info.amount);
      expect((restored.amount.currency as BitcoinCashToken).symbol, "TUSD");
      expect(restored.amount.toString(), "0.6");
      expect(restored.fee, info.fee);
    });
  });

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
