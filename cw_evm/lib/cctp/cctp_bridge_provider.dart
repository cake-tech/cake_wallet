import "dart:convert";
import "dart:typed_data";

import "package:cw_core/amount/money.dart";
import "package:cw_core/bridge_quote.dart";
import "package:cw_core/bridge_transfer_status.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_evm/bridge_provider.dart";
import "package:cw_evm/cctp/cctp_config.dart";
import "package:cw_evm/contract/oft.dart" show addressToBytes32;
import "package:cw_evm/contract/token_messenger_v2.dart";
import "package:cw_evm/evm_chain_transaction_priority.dart";
import "package:cw_evm/evm_chain_wallet.dart";
import "package:hex/hex.dart" as hex;

class CctpBridgeProvider extends BridgeProvider {
  static const String _irisBaseUrl = "https://iris-api.circle.com/v2";

  static const int _fastTransferFinalityThreshold = 1000;

  // the fee rate comes in basis points (1/10000) and can be fractional (e.g. 1.3)
  static const int _feeRatePrecision = 100;
  static final BigInt _feeRateDenominator = BigInt.from(10000 * _feeRatePrecision);

  @override
  Map<int, String> get tokenAddressByChainId => CctpConfig.usdcTokenAddressByChainId;

  @override
  Future<BridgeQuote> quoteTransfer({
    required EVMChainWallet wallet,
    required Erc20Token token,
    required int sourceChainId,
    required int destinationChainId,
    required BigInt amount,
    required String recipientAddress,
  }) async {
    final sourceDomain = CctpConfig.domainByChainId[sourceChainId]!;
    final destinationDomain = CctpConfig.domainByChainId[destinationChainId]!;

    addressToBytes32(recipientAddress);

    final uri = Uri.parse(
      "$_irisBaseUrl/burn/USDC/fees/$sourceDomain/$destinationDomain?forward=true",
    );
    final response = await ProxyWrapper().get(clearnetUri: uri);

    if (response.statusCode != 200) {
      throw ServerResponseException("Failed to fetch the bridge fee (${response.statusCode})");
    }

    final fees = json.decode(response.body) as List<dynamic>;
    final fastTransfer = fees.firstWhere(
      (fee) => fee["finalityThreshold"] == _fastTransferFinalityThreshold,
    );
    final minimumFee = fastTransfer["minimumFee"] as num;
    final forwardFee = fastTransfer["forwardFee"]["med"] as int;

    final feeRate = BigInt.from((minimumFee * _feeRatePrecision).round());
    // round division up so that the Fast Transfer does not turn into a Standard one
    final protocolFee =
        (amount * feeRate + _feeRateDenominator - BigInt.one) ~/ _feeRateDenominator;
    final maxFee = protocolFee + BigInt.from(forwardFee);

    return BridgeQuote(
      fee: Money(maxFee, token),
      receiveAmount: Money(amount - maxFee, token),
      approvalSpender: CctpConfig.tokenMessenger,
    );
  }

  @override
  Future<PendingTransaction> executeTransfer({
    required EVMChainWallet wallet,
    required Erc20Token token,
    required int sourceChainId,
    required int destinationChainId,
    required BigInt amount,
    required String recipientAddress,
    required BridgeQuote quote,
    required EVMChainTransactionPriority priority,
    required bool useBlinkProtection,
  }) async {
    final destinationDomain = CctpConfig.domainByChainId[destinationChainId]!;
    final mintRecipient = addressToBytes32(recipientAddress);

    final dataHex = encodeDepositForBurnWithHook(
      amount: amount,
      destinationDomain: destinationDomain,
      mintRecipient: mintRecipient,
      burnToken: token.contractAddress,
      destinationCaller: Uint8List(32),
      maxFee: quote.fee.amount,
      minFinalityThreshold: _fastTransferFinalityThreshold,
      hookData: hex.HEX.decode(CctpConfig.forwardingHookData),
    );

    return wallet.createCallDataTransaction(
      CctpConfig.tokenMessenger,
      dataHex,
      Money.zero(token),
      priority,
      token.contractAddress,
      amount,
      useBlinkProtection: useBlinkProtection,
    );
  }

  @override
  Future<BridgeTransferStatus?> getTransferStatus({
    required int sourceChainId,
    required String sourceTxHash,
  }) async {
    final sourceDomain = CctpConfig.domainByChainId[sourceChainId]!;

    final uri = Uri.parse("$_irisBaseUrl/messages/$sourceDomain?transactionHash=$sourceTxHash");
    final response = await ProxyWrapper().get(clearnetUri: uri);

    if (response.statusCode != 200) return null;

    final messages = json.decode(response.body)["messages"] as List<dynamic>;
    if (messages.isEmpty) return null;

    final message = messages.first;
    final forwardState = message["forwardState"];

    if (forwardState == "COMPLETE" || message["destinationMintTxHash"] != null) {
      return const BridgeTransferStatus(isDelivered: true);
    }

    return BridgeTransferStatus(isFailed: forwardState == "FAILED");
  }
}
