import "package:cake_wallet/evm/evm.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";

const _usdtEthereumMainnet = "0xdac17f958d2ee523a2206206994597c13d831ec7";

class EvmApprovalException extends CakeException {
  const EvmApprovalException(super.message);
}

Future<PendingTransaction?> buildApprovalNeeded({
  required WalletBase wallet,
  required String spender,
  required String tokenContract,
  required BigInt requiredAmount,
  required TransactionPriority? priority,
  required bool useBlinkProtection,
  int? sourceTokenDecimals,
}) {
  final erc20Token = wallet.balance.keys.whereType<Erc20Token>().firstWhere(
    (t) => t.contractAddress.toLowerCase() == tokenContract.toLowerCase(),
    orElse: () => Erc20Token(
      name: "",
      symbol: "",
      contractAddress: tokenContract,
      decimal: sourceTokenDecimals ?? 18,
      enabled: true,
    ),
  );

  return evm!.createTokenApproval(
    wallet,
    Money(requiredAmount, erc20Token),
    spender,
    priority,
    useBlinkProtection: useBlinkProtection,
  );
}

Future<bool> waitForApprovalUpdate({
  required WalletBase wallet,
  required String tokenContract,
  required String spender,
  required BigInt requiredAmount,
  bool waitForExactMatch = false,
  Duration pollInterval = const Duration(seconds: 1),
  int maxAttempts = 30,
}) async {
  int attempts = 0;

  printV(
    "[evm approval] Starting allowance check. Target: $requiredAmount (Exact match: $waitForExactMatch)",
  );

  while (attempts < maxAttempts) {
    try {
      final currentAllowance = await evm!.getAllowance(wallet, tokenContract, spender);

      if (currentAllowance != null) {
        printV("[evm approval] Current Allowance: $currentAllowance / Target: $requiredAmount");

        if (waitForExactMatch) {
          // For Reset (Target 0): We need it to be exactly 0 (or less, though it can't be negative)
          if (currentAllowance <= requiredAmount) {
            printV("[evm approval] Allowance reset verified!");
            return true;
          }
        } else {
          // For Approval: We need it to be at least the required amount
          if (currentAllowance >= requiredAmount) {
            printV("[evm approval] Allowance verified!");
            return true;
          }
        }
      }
    } catch (e) {
      printV("[evm approval] Allowance check error: $e");
    }

    await Future.delayed(pollInterval);
    attempts++;
  }

  printV("[evm approval] Allowance check timed out.");
  return false;
}

Future<PendingTransaction> buildApproveThenSwap({
  required WalletBase wallet,
  required String spender,
  required String tokenContract,
  required BigInt requiredAmount,
  required int sourceTokenDecimals,
  required TransactionPriority? priority,
  required bool useBlinkProtection,
  required Future<PendingTransaction> Function() buildSwap,
}) async {
  final needsApproval = tokenContract.isNotEmpty && requiredAmount > BigInt.zero
      ? await evm!.isApprovalRequired(wallet, tokenContract, spender, requiredAmount)
      : false;

  printV(
    "[evm approval] Approval required: $needsApproval for token $tokenContract with amount $requiredAmount",
  );

  if (!needsApproval) {
    return buildSwap();
  }

  // USDT Approval Flow (Special Case). We must reset allowance to 0 first.
  final isUSDTMainnet = wallet.chainId == 1 && tokenContract.toLowerCase() == _usdtEthereumMainnet;
  final currentAllowance = isUSDTMainnet
      ? await evm!.getAllowance(wallet, tokenContract, spender)
      : null;
  final needsReset = currentAllowance != null && currentAllowance > BigInt.zero;

  if (needsReset) {
    printV(
      "[evm approval] currentAllowance USDT: $currentAllowance. Resetting to 0 before setting new allowance.",
    );
  }

  Future<PendingTransaction> buildApproval(BigInt amount) async {
    final approvalTx = await buildApprovalNeeded(
      wallet: wallet,
      spender: spender,
      tokenContract: tokenContract,
      requiredAmount: amount,
      sourceTokenDecimals: sourceTokenDecimals,
      priority: priority,
      useBlinkProtection: useBlinkProtection,
    );

    if (approvalTx == null) {
      throw const EvmApprovalException("Failed to build approval transaction");
    }
    return approvalTx;
  }

  Future<void> sendApproval(PendingTransaction approvalTx, BigInt amount) async {
    printV(
      "[evm approval] Submitting approval transaction for token $tokenContract with amount $amount",
    );
    await approvalTx.commit();

    final isReset = amount == BigInt.zero;
    final isApproved = await waitForApprovalUpdate(
      wallet: wallet,
      tokenContract: tokenContract,
      spender: spender,
      requiredAmount: amount,
      waitForExactMatch: isReset,
    );

    if (!isApproved) {
      throw EvmApprovalException(
        isReset
            ? "Failed to reset USDT allowance. Please try again."
            : "Approval transaction failed or timed out on-chain. Try again.",
      );
    }
    printV("[evm approval] Approval to $amount confirmed on-chain.");
  }

  final firstApproval = await buildApproval(needsReset ? BigInt.zero : requiredAmount);

  return ApproveThenSwapTransaction(firstApproval, () async {
    await sendApproval(firstApproval, needsReset ? BigInt.zero : requiredAmount);
    if (needsReset) {
      await sendApproval(await buildApproval(requiredAmount), requiredAmount);
    }

    final swapTx = await buildSwap();
    await swapTx.commit();
    return swapTx;
  });
}

class ApproveThenSwapTransaction with PendingTransaction {
  ApproveThenSwapTransaction(this._firstApproval, this._send);

  final PendingTransaction _firstApproval;
  final Future<PendingTransaction> Function() _send;
  PendingTransaction? _swap;

  PendingTransaction get _current => _swap ?? _firstApproval;

  @override
  String get id => _current.id;

  @override
  Money get amount => _current.amount;

  @override
  Money get fee => _current.fee;

  @override
  String get amountFormatted => _current.amountFormatted;

  @override
  String get feeFormatted => _current.feeFormatted;

  @override
  String get feeFormattedValue => _current.feeFormattedValue;

  @override
  String get hex => _current.hex;

  @override
  String? get evmTxHashFromRawHex => _current.evmTxHashFromRawHex;

  @override
  Future<void> commit() async => _swap = await _send();

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();
}
