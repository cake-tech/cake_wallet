import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/bloc/onramper_headless_checkout_bloc.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/onramper_headless_checkout/onramper_checkout_quote_summary.dart";
import "package:cake_wallet/new-ui/widgets/onramper_headless_checkout/onramper_checkout_status_view.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:onramper_flutter/onramper_flutter.dart";

enum OnramperHeadlessCheckoutExit { closed, webCheckoutRequested }

class OnramperHeadlessCheckoutPage extends StatelessWidget {
  const OnramperHeadlessCheckoutPage({required this.bloc, super.key});

  final OnramperHeadlessCheckoutBloc bloc;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => bloc,
    child: SafeArea(
      bottom: false,
      child: Container(
        key: const ValueKey("onramper_headless_checkout_page"),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          gradient: LinearGradient(
            colors: [
              Theme.of(context).colorScheme.surface,
              Theme.of(context).colorScheme.surfaceDim,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              ModalTopBar(
                testId: "onramper_headless_checkout_page_top_bar",
                title: "${S.of(context).buy} ${bloc.args.curr.fullName ?? bloc.args.curr.title}",
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
                onLeadingPressed: () => _exit(context, OnramperHeadlessCheckoutExit.closed),
                leadingSemanticLabel: S.of(context).seed_alert_back,
              ),
              Expanded(
                child: BlocBuilder<OnramperHeadlessCheckoutBloc, OnramperHeadlessCheckoutState>(
                  builder: (context, state) => switch (state) {
                    OnramperHeadlessCheckoutNotLoaded() => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 16,
                        children: [
                          const CircularProgressIndicator(),
                          Text(S.of(context).onramper_checkout_preparing),
                        ],
                      ),
                    ),
                    OnramperHeadlessCheckoutReady(:final requirements) =>
                      OnramperCheckoutQuoteSummary(args: bloc.args, quote: requirements.quote),
                    OnramperHeadlessCheckoutPaymentPending(:final transactionId) =>
                      OnramperCheckoutStatusView(
                        icon: Icons.hourglass_top_rounded,
                        iconSemanticLabel: S.of(context).processing,
                        title: S.of(context).processing,
                        message: S.of(context).onramper_checkout_payment_pending,
                        details: _transactionIdDetails(context, transactionId),
                      ),
                    OnramperHeadlessCheckoutCompleted(:final transactionId) =>
                      OnramperCheckoutStatusView(
                        icon: Icons.check_circle_outline_rounded,
                        iconSemanticLabel: S.of(context).onramper_checkout_completed,
                        title: S.of(context).onramper_checkout_completed,
                        message: S.of(context).onramper_checkout_completed_description,
                        details: _transactionIdDetails(context, transactionId),
                      ),
                    OnramperHeadlessCheckoutFailed(:final message, :final supportCode) =>
                      OnramperCheckoutStatusView(
                        icon: Icons.warning_amber_outlined,
                        iconSemanticLabel: S.of(context).error,
                        title: S.of(context).could_not_proceed_with_trade,
                        message: message,
                        details: [
                          if (supportCode != null)
                            S.of(context).onramper_checkout_support_code(supportCode),
                        ],
                      ),
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: BlocBuilder<OnramperHeadlessCheckoutBloc, OnramperHeadlessCheckoutState>(
                  builder: (context, state) => switch (state) {
                    OnramperHeadlessCheckoutNotLoaded() => const SizedBox(height: 52),
                    OnramperHeadlessCheckoutReady(:final requirements) =>
                      OnramperCheckoutButton(requirements: requirements),
                    OnramperHeadlessCheckoutSubmitted() => NewPrimaryButton(
                      testId: "onramper_headless_checkout_close_button",
                      onPressed: () => _exit(context, OnramperHeadlessCheckoutExit.closed),
                      text: S.of(context).close,
                      color: Theme.of(context).colorScheme.primary,
                      textColor: Theme.of(context).colorScheme.onPrimary,
                    ),
                    OnramperHeadlessCheckoutFailed(:final canFallBackToWebCheckout) => Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        NewPrimaryButton(
                          testId: "onramper_headless_checkout_retry_button",
                          onPressed: () => bloc.add(const CheckoutRetryRequested()),
                          text: S.of(context).try_again,
                          color: Theme.of(context).colorScheme.primary,
                          textColor: Theme.of(context).colorScheme.onPrimary,
                        ),
                        if (canFallBackToWebCheckout)
                          NewPrimaryButton(
                            testId: "onramper_headless_checkout_web_fallback_button",
                            onPressed: () =>
                                _exit(context, OnramperHeadlessCheckoutExit.webCheckoutRequested),
                            text: S.of(context).onramper_checkout_continue_in_browser,
                            color: Theme.of(context).colorScheme.surfaceContainer,
                            textColor: Theme.of(context).colorScheme.onSurface,
                          ),
                      ],
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  List<String> _transactionIdDetails(BuildContext context, String? transactionId) => [
    if (transactionId != null)
      "${S.of(context).transaction_details_transaction_id}: $transactionId",
  ];

  void _exit(BuildContext context, OnramperHeadlessCheckoutExit exit) =>
      Navigator.of(context).pop(exit);
}
