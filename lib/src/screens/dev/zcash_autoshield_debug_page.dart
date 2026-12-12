import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/view_model/dev/zcash_autoshield_debug.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

class DevZcashAutoshieldDebugPage extends BasePage {
  DevZcashAutoshieldDebugPage(this.viewModel) {
    viewModel.refresh();
  }

  final DevZcashAutoshieldDebug viewModel;

  @override
  String? get title => '[dev] zcash autoshield';

  @override
  Widget body(BuildContext context) {
    return Observer(
      builder: (_) {
        final log = viewModel.log.isNotEmpty
            ? viewModel.log
            : viewModel.busy
                ? ''
                : 'no false autoshield conditions';
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  log,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontFamily: 'Monospace'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                children: [
                  PrimaryButton(
                    text: 'Refresh',
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    textColor: Theme.of(context).colorScheme.onSurface,
                    isDisabled: viewModel.busy,
                    onPressed: viewModel.refresh,
                  ),
                  const SizedBox(height: 8),
                  PrimaryButton(
                    text: 'Run autoshield',
                    color: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                    isDisabled: viewModel.busy,
                    onPressed: viewModel.runAutoshield,
                  ),
                  TextButton(
                    onPressed: viewModel.log.isEmpty
                        ? null
                        : () {
                            Clipboard.setData(ClipboardData(text: viewModel.log));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Logs copied to clipboard'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                    child: const Text('Copy'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
