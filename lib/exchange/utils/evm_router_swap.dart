import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";

void ensureSufficientSwapBalance(
  WalletBase wallet,
  CryptoCurrency depositCurrency,
  String tokenContract,
  BigInt tokenAmount,
  BigInt nativeAmount,
) {
  final native = wallet.currency;
  final nativeBalance = wallet.balance[native]?.available ?? Money.zero(native);
  if (nativeBalance < Money(nativeAmount, native)) {
    throw TransactionGenerationException(S.current.tx_wrong_balance_exception(native.title));
  }

  final isNativeSource =
      tokenContract.isEmpty ||
      tokenContract == "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ||
      tokenContract == "0x0000000000000000000000000000000000000000";
  if (isNativeSource || tokenAmount <= BigInt.zero) {
    return;
  }

  final token = _walletToken(wallet, tokenContract);
  final tokenBalance = token != null ? wallet.balance[token]?.available : null;
  if (token == null || tokenBalance == null || tokenBalance < Money(tokenAmount, token)) {
    throw TransactionGenerationException(
      S.current.tx_wrong_balance_exception((token ?? depositCurrency).title),
    );
  }
}

/// Builds the call to a swap [router] that pulls [tokenAmount] of [tokenContract].
///
/// When the router's allowance is short, the result is the approval, signed for the
/// confirmation screen. Committing it sends the approval, then signs and sends the swap.
Future<PendingTransaction> createRouterSwapTransaction({
  required WalletBase wallet,
  required CryptoCurrency depositCurrency,
  required String router,
  required String data,
  required BigInt value,
  required String tokenContract,
  required BigInt tokenAmount,
  required TransactionPriority? priority,
  required bool useBlinkProtection,
}) async {
  ensureSufficientSwapBalance(wallet, depositCurrency, tokenContract, tokenAmount, value);

  Future<PendingTransaction> buildSwap() {
    printV("[Router swap] Building swap transaction");
    return evm!.createRawCallDataTransaction(
      wallet,
      router,
      data,
      Money(value, wallet.currency),
      priority,
      sourceTokenAddress: tokenContract,
      sourceTokenAmount: tokenAmount,
      useBlinkProtection: useBlinkProtection,
    );
  }

  final needsApproval = tokenContract.isNotEmpty && tokenAmount > BigInt.zero
      ? await evm!.isApprovalRequired(wallet, tokenContract, router, tokenAmount)
      : false;

  printV("[Router swap] Approval required: $needsApproval for $tokenAmount of $tokenContract");

  if (!needsApproval) {
    return buildSwap();
  }

  // USDT Approval Flow (Special Case). We must reset allowance to 0 first.
  final isUSDTMainnet =
      wallet.chainId == 1 &&
      tokenContract.toLowerCase() == "0xdac17f958d2ee523a2206206994597c13d831ec7";
  final currentAllowance = isUSDTMainnet
      ? await evm!.getAllowance(wallet, tokenContract, router)
      : null;
  final needsReset = currentAllowance != null && currentAllowance > BigInt.zero;

  if (needsReset) {
    printV(
      "[Router swap] currentAllowance USDT: $currentAllowance. Resetting to 0 before setting new allowance.",
    );
  }

  final token = _walletToken(wallet, tokenContract)!;

  Future<PendingTransaction> buildApproval(BigInt amount) => evm!.createTokenApproval(
    wallet,
    Money(amount, token),
    router,
    priority,
    useBlinkProtection: useBlinkProtection,
  );

  Future<void> sendApproval(PendingTransaction approvalTx, BigInt amount) async {
    printV("[Router swap] Submitting approval of $amount of $tokenContract");
    await approvalTx.commit();

    final isReset = amount == BigInt.zero;
    final isApproved = await _waitForApprovalUpdate(
      wallet: wallet,
      tokenContract: tokenContract,
      spender: router,
      requiredAmount: amount,
      waitForExactMatch: isReset,
    );

    if (!isApproved) {
      throw Exception(
        isReset
            ? "Failed to reset USDT allowance. Please try again."
            : "Approval transaction failed or timed out on-chain. Try again.",
      );
    }
    printV("[Router swap] Approval to $amount confirmed on-chain.");
  }

  final firstApproval = await buildApproval(needsReset ? BigInt.zero : tokenAmount);

  return _ApproveThenSwapTransaction(firstApproval, () async {
    await sendApproval(firstApproval, needsReset ? BigInt.zero : tokenAmount);
    if (needsReset) {
      await sendApproval(await buildApproval(tokenAmount), tokenAmount);
    }

    final swapTx = await buildSwap();
    await swapTx.commit();
    return swapTx;
  });
}

Erc20Token? _walletToken(WalletBase wallet, String tokenContract) => wallet.balance.keys
    .whereType<Erc20Token>()
    .where((t) => t.contractAddress.toLowerCase() == tokenContract.toLowerCase())
    .firstOrNull;

Future<bool> _waitForApprovalUpdate({
  required WalletBase wallet,
  required String tokenContract,
  required String spender,
  required BigInt requiredAmount,
  bool waitForExactMatch = false,
}) async {
  int attempts = 0;
  const int maxAttempts = 30; // ~60 seconds

  printV(
    "[Router swap] Starting allowance check. Target: $requiredAmount (Exact match: $waitForExactMatch)",
  );

  while (attempts < maxAttempts) {
    try {
      final currentAllowance = await evm!.getAllowance(wallet, tokenContract, spender);

      if (currentAllowance != null) {
        printV("[Router swap] Current Allowance: $currentAllowance / Target: $requiredAmount");

        if (waitForExactMatch) {
          // For Reset (Target 0): We need it to be exactly 0 (or less, though it can't be negative)
          if (currentAllowance <= requiredAmount) {
            printV("[Router swap] Allowance reset verified!");
            return true;
          }
        } else {
          // For Approval: We need it to be at least the required amount
          if (currentAllowance >= requiredAmount) {
            printV("[Router swap] Allowance verified!");
            return true;
          }
        }
      }
    } catch (e) {
      printV("[Router swap] Allowance check error: $e");
    }

    await Future.delayed(const Duration(seconds: 1));
    attempts++;
  }

  printV("[Router swap] Allowance check timed out.");
  return false;
}

class _ApproveThenSwapTransaction with PendingTransaction {
  _ApproveThenSwapTransaction(this._firstApproval, this._send);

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
