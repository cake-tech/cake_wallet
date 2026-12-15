import "dart:io";

import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/error_report/error_report_page.dart";
import "package:cake_wallet/new-ui/widgets/modal_page_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/base_page.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/utils/date_formatter.dart";
import "package:cake_wallet/utils/log_files.dart";
import "package:cake_wallet/utils/exception_handler.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter/material.dart";

class LogFilesPage extends BasePage {
  @override
  bool get hideAppBar => true;

  @override
  Widget body(BuildContext context) => ModalPageWrapper(
        topBar: ModalTopBar(
          title: S.of(context).export_logs,
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: () => Navigator.of(context).pop(),
        ),
        content: NewListSections(sections: {
          "export_everything": [
            ListItemRegularRow(
              keyValue: "export_everything",
              label: S.of(context).export_everything,
              onTap: () => exportLogs(
                context,
                LogExportArguments(
                  title: S.of(context).export_everything,
                  files: () async => [await printV.zipAll()],
                ),
              ),
            ),
          ],
          "log_sessions": [
            for (final session in printV.sessions)
              ListItemRegularRow(
                keyValue: session.path,
                label: DateFormatter.withCurrentLocal().format(CakeLogger.sessionTime(session)),
                onTap: () => Navigator.of(context).pushNamed(Routes.logSessionPage, arguments: session),
              ),
          ],
        }),
      );
}

class LogSessionPage extends BasePage {
  LogSessionPage(this.session);

  final Directory session;

  @override
  bool get hideAppBar => true;

  @override
  Widget body(BuildContext context) => ModalPageWrapper(
        topBar: ModalTopBar(
          title: DateFormatter.withCurrentLocal().format(CakeLogger.sessionTime(session)),
          leadingIcon: const Icon(Icons.arrow_back_ios_new),
          leadingSemanticLabel: S.of(context).seed_alert_back,
          onLeadingPressed: () => Navigator.of(context).pop(),
        ),
        content: NewListSections(sections: {
          "export_all": [
            ListItemRegularRow(
              keyValue: "export_all_logs",
              label: S.of(context).export_all_logs,
              onTap: () => exportLogs(
                context,
                LogExportArguments(
                  title: S.of(context).export_all_logs,
                  files: () async => CakeLogger.sessionFiles(session),
                ),
              ),
            ),
          ],
          "log_files": [
            for (final file in CakeLogger.sessionFiles(session))
              ListItemRegularRow(
                keyValue: file.path,
                label: logDisplayName(file),
                iconPath: logIconPath(file),
                iconColor:
                    logIconPath(file) == defaultLogIconPath ? Theme.of(context).colorScheme.onSurface : null,
                onTap: () => exportLogs(
                  context,
                  LogExportArguments(title: logDisplayName(file), files: () async => [file]),
                ),
              ),
          ],
        }),
      );
}

class LogExportArguments {
  const LogExportArguments({required this.title, required this.files});

  final String title;
  final Future<List<File>> Function() files;
}

Future<void> exportLogs(BuildContext context, LogExportArguments arguments) async {
  final method = await Navigator.of(context).pushNamed(Routes.logExportPage, arguments: arguments);
  if (method == ErrorReportMethod.support && context.mounted) {
    await ExceptionHandler.openSupportChat(context);
  }
}

class LogExportPage extends BasePage {
  LogExportPage(this.arguments);

  final LogExportArguments arguments;

  @override
  bool get hideAppBar => true;

  @override
  Widget body(BuildContext context) => ErrorReportPage(
        title: arguments.title,
        showFiles: false,
        isSubpage: true,
        onSend: (method) async => ExceptionHandler.sendLogs(await arguments.files(), method),
      );
}
