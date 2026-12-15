import 'package:cake_wallet/src/screens/wallet_connect/services/bottom_sheet_service.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import 'package:flutter/material.dart';

class BottomSheetListener extends StatefulWidget {
  final BottomSheetService bottomSheetService;
  final Widget child;

  const BottomSheetListener({
    required this.bottomSheetService,
    required this.child,
    super.key,
  });

  @override
  BottomSheetListenerState createState() => BottomSheetListenerState();
}

class BottomSheetListenerState extends State<BottomSheetListener> {
  @override
  void initState() {
    super.initState();
    widget.bottomSheetService.currentSheet.addListener(_showBottomSheet);
    widget.bottomSheetService.isOnHold.addListener(_showBottomSheet);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showBottomSheet());
  }

  @override
  void dispose() {
    widget.bottomSheetService.currentSheet.removeListener(_showBottomSheet);
    widget.bottomSheetService.isOnHold.removeListener(_showBottomSheet);
    super.dispose();
  }

  Future<void> _showBottomSheet() async {
    if (!mounted || widget.bottomSheetService.isOnHold.value) {
      return;
    }
    final item = widget.bottomSheetService.currentSheet.value;
    if (item != null && !item.isPresented) {
      item.isPresented = true;
      try {
        final value = await showModalBottomSheet(
          context: context,
          isDismissible: item.isModalDismissible,
          backgroundColor: Color.fromARGB(0, 0, 0, 0),
          isScrollControlled: true,
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
          builder: (BuildContext bottomSheetContext) {
            if (item.closeAfter > 0) {
              Future.delayed(Duration(seconds: item.closeAfter), () {
                try {
                  final navigator = Navigator.maybeOf(bottomSheetContext, rootNavigator: false);
                  navigator?.maybePop();
                } catch (e) {
                  // the context is invalid as the bottom sheet was already closed,
                  // this is expected and can be safely ignored
                }
              });
            }
            return Material(
              color: Theme.of(context).colorScheme.surface,
              shape: const RoundedBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
              child: Padding(
                padding: EdgeInsets.only(
                  top: 16,
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Row(
                    //   mainAxisAlignment: MainAxisAlignment.end,
                    //   children: [
                    //     IconButton(
                    //       color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    //       padding: const EdgeInsets.all(0.0),
                    //       visualDensity: VisualDensity.compact,
                    //       onPressed: () {
                    //         if (Navigator.canPop(context)) {
                    //           Navigator.pop(context);
                    //         }
                    //       },
                    //       icon: Icon(
                    //         Icons.close_sharp,
                    //         color: Theme.of(context).colorScheme.onSurfaceVariant,
                    //       ),
                    //     ),
                    //   ],
                    // ),
                    Flexible(child: item.widget),
                  ],
                ),
              ),
            );
          },
        );

        if (!item.completer.isCompleted) {
          item.completer.complete(value);
        }
        widget.bottomSheetService.showNext();
      } catch (e) {
        if (!item.completer.isCompleted) {
          item.completer.complete(null);
        }
        widget.bottomSheetService.showNext();
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
