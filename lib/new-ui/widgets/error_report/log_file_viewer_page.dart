import "dart:convert";
import "dart:io";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/utils/log_files.dart";
import "package:cake_wallet/utils/share_util.dart";
import "package:flutter/material.dart";
import "package:path/path.dart" as p;

class LogFileViewerPage extends StatefulWidget {
  const LogFileViewerPage({required this.file, super.key});

  final File file;

  @override
  State<LogFileViewerPage> createState() => _LogFileViewerPageState();
}

class _LogFileViewerPageState extends State<LogFileViewerPage> {
  static const _topBarHeight = 76.0;

  late final Future<List<String>> _lines = widget.file
      .readAsBytes()
      .then((bytes) => const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true)));

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surface,
        child: Stack(
          children: [
            Positioned.fill(
              child: FutureBuilder<List<String>>(
                future: _lines,
                builder: (context, snapshot) => !snapshot.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : Scrollbar(
                        child: ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            18,
                            _topBarHeight,
                            18,
                            MediaQuery.of(context).padding.bottom + 18,
                          ),
                          itemCount: snapshot.data!.length,
                          itemBuilder: (context, index) => Text(
                            snapshot.data![index],
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                          ),
                        ),
                      ),
              ),
            ),
            Container(
              height: _topBarHeight,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Theme.of(context).colorScheme.surface,
                    Theme.of(context).colorScheme.surface.withAlpha(0),
                  ],
                  stops: const [0.6, 1],
                ),
              ),
            ),
            ModalTopBar(
              title: logDisplayName(widget.file),
              leadingIcon: const Icon(Icons.arrow_back_ios_new),
              leadingSemanticLabel: S.of(context).seed_alert_back,
              onLeadingPressed: () => Navigator.of(context).pop(),
              trailingIcon: Icon(Icons.save, color: Theme.of(context).colorScheme.primary),
              trailingSemanticLabel: S.of(context).save,
              onTrailingPressed: () => ShareUtil.shareFile(
                filePath: widget.file.path,
                fileName: p.basename(widget.file.path),
                context: context,
              ),
            ),
          ],
        ),
      );
}
