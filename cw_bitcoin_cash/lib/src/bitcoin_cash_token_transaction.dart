import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/exceptions.dart";
import "package:cw_bitcoin_cash/src/bitcoin_cash_token_unspent.dart";
import "package:cw_bitcoin_cash/src/exceptions/exceptions.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/exceptions.dart";

class BitcoinCashTokenRecipient {
  const BitcoinCashTokenRecipient({required this.address, required this.amount});

  final BitcoinBaseAddress address;
  final BigInt amount;
}

/// The coins, outputs and fee of a transaction that sends a CashToken
class BitcoinCashTokenTransaction {
  const BitcoinCashTokenTransaction._({
    required this.inputs,
    required this.outputs,
    required this.amount,
    required this.fee,
    required this.hasChange,
  });

  /// [tokenCoins] pay the token amount and [coins] pay the network fee.
  ///
  /// A recipient that receives [sendAll] gets every token of [tokenCoins]. Tokens and satoshis
  /// that are left over go to [changeAddress].
  factory BitcoinCashTokenTransaction.build({
    required BitcoinCashToken token,
    required List<BitcoinCashTokenRecipient> recipients,
    required List<BitcoinCashTokenUnspent> tokenCoins,
    required List<BitcoinUnspent> coins,
    required BitcoinBaseAddress changeAddress,
    required int feeRate,
    required BigInt dustAmount,
    bool sendAll = false,
    String? memo,
  }) {
    final spendableTokenCoins = tokenCoins
        .where((coin) => coin.isFungibleOnly && coin.token.category == token.category)
        .toList()
      // Largest first keeps the number of inputs and with it the fee low
      ..sort((a, b) => b.token.amount.compareTo(a.token.amount));

    final available =
        spendableTokenCoins.fold<BigInt>(BigInt.zero, (sum, coin) => sum + coin.token.amount);
    final amount = sendAll
        ? available
        : recipients.fold<BigInt>(BigInt.zero, (sum, recipient) => sum + recipient.amount);

    if (!sendAll && recipients.any((recipient) => recipient.amount <= BigInt.zero)) {
      throw BitcoinTransactionNoDustException();
    }
    if (amount == BigInt.zero || amount > available) {
      throw TransactionWrongBalanceException(token);
    }

    final inputs = <BitcoinUnspent>[];
    var tokensIn = BigInt.zero;
    for (final coin in spendableTokenCoins) {
      if (tokensIn >= amount) break;
      inputs.add(coin);
      tokensIn += coin.token.amount;
    }

    BitcoinTokenOutput tokenOutput(BitcoinBaseAddress address, BigInt tokenAmount) =>
        BitcoinTokenOutput(
          address: address,
          value: tokenOutputValue,
          token: CashToken(
            category: token.category,
            amount: tokenAmount,
            bitfield: CashTokenUtils.buildBitfield(hasAmount: true),
          ),
        );

    final tokenChange = tokensIn - amount;
    final outputs = <BitcoinBaseOutput>[
      for (final recipient in recipients)
        tokenOutput(recipient.address, sendAll ? amount : recipient.amount),
      if (tokenChange > BigInt.zero) tokenOutput(changeAddress, tokenChange),
    ];

    final outputsValue = tokenOutputValue * BigInt.from(outputs.length);
    var inputsValue =
        inputs.fold<BigInt>(BigInt.zero, (sum, coin) => sum + BigInt.from(coin.value));
    var fee = _fee(inputs.length, outputs, feeRate, memo);

    for (final coin in coins) {
      if (inputsValue >= outputsValue + fee) break;
      inputs.add(coin);
      inputsValue += BigInt.from(coin.value);
      fee = _fee(inputs.length, outputs, feeRate, memo);
    }

    if (inputsValue < outputsValue + fee) {
      throw BitcoinCashTokenFeeException();
    }

    final change = BitcoinOutput(address: changeAddress, value: BigInt.zero, isChange: true);
    final feeWithChange = _fee(inputs.length, [...outputs, change], feeRate, memo);
    final changeValue = inputsValue - outputsValue - feeWithChange;
    final hasChange = changeValue > dustAmount;

    if (hasChange) {
      outputs.add(BitcoinOutput(address: changeAddress, value: changeValue, isChange: true));
    }

    return BitcoinCashTokenTransaction._(
      inputs: inputs,
      outputs: outputs,
      amount: Money(amount, token),
      // Change that is too small for an output of its own is left to the miners
      fee: hasChange ? feeWithChange : inputsValue - outputsValue,
      hasChange: hasChange || tokenChange > BigInt.zero,
    );
  }

  /// The satoshis that every output with a token holds, above the dust limit of such an output
  static final tokenOutputValue = BigInt.from(1000);

  final List<BitcoinUnspent> inputs;
  final List<BitcoinBaseOutput> outputs;
  final Money amount;
  final BigInt fee;
  final bool hasChange;

  // Version, locktime and both counters
  static const _baseSize = 10;

  // The outpoint, the sequence and the largest signature and public key of a P2PKH input
  static const _inputSize = 148;

  static const _outputSize = 34;
  static const _tokenOutputSize = 77;

  /// The fee of a typical payment, to show before there are coins and a recipient to count:
  /// a coin with the token and one for the fee, the recipient, the token change and the change
  static BigInt estimateFee(int feeRate) =>
      BigInt.from((_baseSize + 2 * _inputSize + 2 * _tokenOutputSize + _outputSize) * feeRate);

  static BigInt _fee(int inputsCount, List<BitcoinBaseOutput> outputs, int feeRate, String? memo) {
    var size = _baseSize + inputsCount * _inputSize;

    for (final output in outputs) {
      size += output.toOutput.toBytes().length;
    }

    if (memo != null) {
      final script =
          Script(script: ["OP_RETURN", BytesUtils.toHexString(StringUtils.toBytes(memo))]);
      size += TxOutput(amount: BigInt.zero, scriptPubKey: script).toBytes().length;
    }

    return BigInt.from(size * feeRate);
  }
}
