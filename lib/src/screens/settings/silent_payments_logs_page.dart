import 'dart:io';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/alert_with_two_actions.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/utils/exception_handler.dart';
import 'package:cake_wallet/utils/share_util.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/settings/silent_payments_settings_view_model.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:path_provider/path_provider.dart';

class SilentPaymentsLogPage extends BasePage {
  SilentPaymentsLogPage(this.silentPaymentsSettingsViewModelBase);

  final SilentPaymentsSettingsViewModel silentPaymentsSettingsViewModelBase;

  @override
  String get title => S.current.silent_payments_logs;

  @override
  Widget body(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        FutureBuilder<String>(
          future: silentPaymentsSettingsViewModelBase.getAbbreviatedLogs(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Center(child: CircularProgressIndicator());
            } else if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
              return Center(child: Text('No logs found'));
            } else {
              return SingleChildScrollView(
                controller: ModalScrollController.of(context),
                child: Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Text(
                    snapshot.data!,
                    style:
                        Theme.of(context).textTheme.bodyMedium!.copyWith(fontFamily: 'Monospace'),
                  ),
                ),
              );
            }
          },
        ),
        Positioned(
          child: LoadingPrimaryButton(
            onPressed: () => onExportLogs(context),
            text: S.of(context).export_logs,
            color: Theme.of(context).colorScheme.primary,
            textColor: Theme.of(context).colorScheme.onPrimary,
          ),
          bottom: 24,
          left: 24,
          right: 24,
        )
      ],
    );
  }

  Future<void> onExportLogs(BuildContext context) async {
    final logPath = "${(await getApplicationSupportDirectory()).path}/logs/debug.log";
    if (!File(logPath).existsSync()) return;
    if (!context.mounted) return;
    if (Platform.isAndroid) {
      onExportAndroid(context);
    } else if (Platform.isIOS) {
      await share(context);
    } else {
      await _saveFile();
    }
  }

  void onExportAndroid(BuildContext context) {
    showPopUp<void>(
        context: context,
        builder: (dialogContext) {
          return AlertWithTwoActions(
              alertTitle: S.of(context).export_backup,
              alertContent: S.of(context).select_destination,
              rightButtonText: S.of(context).save,
              leftButtonText: S.of(context).cancel,
              actionLeftButton: () async {
                Navigator.of(dialogContext).pop();
              },
              actionRightButton: () async {
                Navigator.of(dialogContext).pop();
                try {
                  await share(context);
                } catch (e, s) {
                  ExceptionHandler.onError(FlutterErrorDetails(
                    exception: e,
                    stack: s,
                    library: "Export Logs",
                  ));
                }
              });
        });
  }

  Future<void> share(BuildContext context) async {
    final inAppPath = "${(await getApplicationSupportDirectory()).path}/logs/debug.log";
    if (!File(inAppPath).existsSync()) return;
    if (!context.mounted) return;
    await ShareUtil.shareFile(filePath: inAppPath, fileName: "debug.log", context: context);
  }

  Future<void> _saveFile() async {
    final filePath = "${(await getApplicationSupportDirectory()).path}/logs/debug.log";
    if (!File(filePath).existsSync()) return;
    String? outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Your File to desired location',
        fileName: "debug.log",
        lockParentWindow: true);

    if (outputFile == null) return;

    try {
      File debugLogFile = File(filePath);
      await debugLogFile.copy(outputFile);
    } catch (exception, stackTrace) {
      ExceptionHandler.onError(FlutterErrorDetails(
        exception: exception,
        stack: stackTrace,
        library: "Export Logs",
      ));
    }
  }
}
