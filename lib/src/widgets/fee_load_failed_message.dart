import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:flutter/material.dart";

class FeeLoadFailedMessage extends StatelessWidget {
  const FeeLoadFailedMessage({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        S.of(context).fee_load_failed,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      TestId.merge(
        "transaction_details_fee_retry_button_key",
        child: TextButton(
          key: const ValueKey("transaction_details_fee_retry_button_key"),
          style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerRight),
          onPressed: onRetry,
          child: Text(S.of(context).try_again),
        ),
      ),
    ],
  );
}
