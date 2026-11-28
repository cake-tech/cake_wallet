import "package:cake_wallet/new-ui/pages/address_book/address_lookup_page.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";


class NewContactFlow extends StatefulWidget {
  const NewContactFlow({super.key});

  static Future<void> open(BuildContext context) => showCupertinoModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const NewContactFlow(),
  );

  @override
  State<NewContactFlow> createState() => _NewContactFlowState();
}

class _NewContactFlowState extends State<NewContactFlow> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
    child: ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      child: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (_) => MaterialPageRoute(
          builder: (_) => AddressLookupPage(
            onContinue: (result) {
              // TODO: add to ContactDraftCubit and push the create-contact page.
            },
          ),
        ),
      ),
    ),
  );
}
