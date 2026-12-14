import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/reactions/on_authentication_state_change.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_mobx/flutter_mobx.dart";

class WalletLoadingPage extends StatelessWidget {
  const WalletLoadingPage();

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) {
        SystemNavigator.pop();
      }
    },
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Observer(
            builder: (_) => Column(
              spacing: 18,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loginError.value == null)
                  const CupertinoActivityIndicator(radius: 18,),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    loginError.value == null
                        ? S.of(context).loading_your_wallet
                        : loginError.value.toString().trim(),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: loginError.value == null
                          ? Theme.of(context).colorScheme.onSurface
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
