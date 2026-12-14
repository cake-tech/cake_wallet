import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

const _sheetCornerRadius = 30.0;

Route<T> sheetPageRoute<T>(WidgetBuilder builder) =>
    MaterialPageRoute<T>(builder: (context) => SheetPageFrame(child: builder(context)));

Future<T?> showSheetFlow<T>(BuildContext context, {required WidgetBuilder builder}) =>
    showCupertinoModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: builder,
    );

void closeSheet(BuildContext context) => Navigator.of(context, rootNavigator: true).pop();

class SheetPageFrame extends StatelessWidget {
  const SheetPageFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: child,
      ),
    ),
  );
}

class SheetFlow extends StatefulWidget {
  const SheetFlow({required this.initialPage, super.key});

  final WidgetBuilder initialPage;

  @override
  State<SheetFlow> createState() => _SheetFlowState();
}

class _SheetFlowState extends State<SheetFlow> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
    child: ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(_sheetCornerRadius)),
      child: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (_) => sheetPageRoute(widget.initialPage),
      ),
    ),
  );
}
