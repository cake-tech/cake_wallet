import "dart:io";

import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/error_report/log_file_viewer_page.dart";
import "package:cake_wallet/new-ui/widgets/modal_page_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:cake_wallet/utils/log_files.dart";
import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

enum ErrorReportMethod { support, email, save }

class ErrorReportPage extends StatefulWidget {
  const ErrorReportPage({
    required this.onSend,
    this.files = const [],
    this.message,
    this.title,
    this.showFiles = true,
    this.isSubpage = false,
    super.key,
  });

  final String? message;
  final String? title;
  final bool showFiles;

  final bool isSubpage;

  final List<File> files;
  final Future<bool> Function(ErrorReportMethod method) onSend;

  @override
  State<ErrorReportPage> createState() => _ErrorReportPageState();
}

class _ErrorReportPageState extends State<ErrorReportPage> {
  var _method = ErrorReportMethod.support;
  var _isSending = false;

  Future<void> _send() async {
    setState(() => _isSending = true);
    var sent = false;
    try {
      sent = await widget.onSend(_method);
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
    if (sent && mounted) {
      Navigator.of(context).pop(_method);
    }
  }

  Future<void> _openLog(File file) => showCupertinoModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        expand: true,
        builder: (_) => LogFileViewerPage(file: file),
      );

  ListItemRegularRow _methodRow(ErrorReportMethod method, String label, String subtitle, String icon) =>
      ListItemRegularRow(
        keyValue: method.name,
        label: label,
        subtitle: subtitle,
        subtitleColor: Theme.of(context).colorScheme.onSurfaceVariant,
        iconPath: icon,
        iconColor: Theme.of(context).colorScheme.onSurface,
        trailingWidget: _method == method
            ? Icon(Icons.check, size: 24, color: Theme.of(context).colorScheme.primary)
            : null,
        showArrow: false,
        onTap: () => setState(() => _method = method),
      );

  @override
  Widget build(BuildContext context) => ModalPageWrapper(
        topBar: ModalTopBar(
          title: widget.title ?? S.of(context).send_report,
          leadingIcon: Icon(widget.isSubpage ? Icons.arrow_back_ios_new : Icons.close),
          leadingSemanticLabel: widget.isSubpage ? S.of(context).seed_alert_back : S.of(context).close,
          onLeadingPressed: () => Navigator.of(context).pop(),
        ),
        content: Column(
          spacing: 24,
          children: [
            if (widget.message != null)
              Column(
                spacing: 12,
                children: [
                  CakeImageWidget(
                    imageUrl: "assets/images/warning.svg",
                    width: 50,
                    height: 50,
                    color: context.currentTheme.customColors.warningOutlineColor,
                  ),
                  Text(
                    widget.message!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          color: context.currentTheme.customColors.warningOutlineColor,
                        ),
                  ),
                  Text(
                    S.of(context).send_report_description,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            NewListSections(
              sections: {
                if (widget.showFiles)
                  "logs": [
                    for (final file in widget.files)
                      ListItemRegularRow(
                        keyValue: file.path,
                        label: logDisplayName(file),
                        iconPath: logIconPath(file),
                        iconColor: logIconPath(file) == defaultLogIconPath
                            ? Theme.of(context).colorScheme.onSurface
                            : null,
                        onTap: () => _openLog(file),
                      ),
                  ],
                "methods": [
                  _methodRow(
                    ErrorReportMethod.support,
                    S.of(context).support_ticket,
                    S.of(context).send_report_support_description,
                    "assets/new-ui/error_report/support.svg",
                  ),
                  if (defaultTargetPlatform == TargetPlatform.android ||
                      defaultTargetPlatform == TargetPlatform.iOS)
                    _methodRow(
                      ErrorReportMethod.email,
                      S.of(context).email,
                      S.of(context).send_report_email_description,
                      "assets/new-ui/error_report/email.svg",
                    ),
                  _methodRow(
                    ErrorReportMethod.save,
                    S.of(context).save_to_device,
                    S.of(context).save_reports_description,
                    "assets/new-ui/error_report/save.svg",
                  ),
                ],
              },
            ),
          ],
        ),
        bottomContent: NewPrimaryButton(
          onPressed: _send,
          isLoading: _isSending,
          text: S.of(context).continue_text,
          color: Theme.of(context).colorScheme.primary,
          textColor: Theme.of(context).colorScheme.onPrimary,
        ),
      );
}
