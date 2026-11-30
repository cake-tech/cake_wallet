import "package:cake_wallet/di.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/pages/address_book/address_lookup_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_details_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/create_contact_page.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_details/contact_details_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/new_contact/contact_draft_cubit.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";


Route<T> sheetPageRoute<T>(WidgetBuilder builder) =>
    MaterialPageRoute<T>(builder: (context) => SheetPageFrame(child: builder(context)));


class SheetPageFrame extends StatelessWidget {
  const SheetPageFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Material(
        color: Theme
            .of(context)
            .colorScheme
            .surface,
        child: SafeArea(
          top: false,
          child: Padding(

            padding: EdgeInsets.only(bottom: MediaQuery
                .viewInsetsOf(context)
                .bottom),
            child: child,
          ),
        ),
      );
}


class NewContactFlow extends StatefulWidget {
  const NewContactFlow({super.key});

  static Future<void> open(BuildContext context) =>
      showCupertinoModalBottomSheet<void>(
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
  Widget build(BuildContext context) =>
      BlocProvider<ContactDraftCubit>(

        create: (_) => getIt.get<ContactDraftCubit>(),
        child: NavigatorPopHandler(

          onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            child: Navigator(
              key: _navigatorKey,
              onGenerateRoute: (_) =>
                  sheetPageRoute(
                        (routeContext) =>
                        AddressLookupPage(
                          onContinue: (selection) {
                            routeContext.read<ContactDraftCubit>().addSelection(selection);
                            Navigator.of(
                              routeContext,
                            ).pushReplacement(sheetPageRoute((_) => const CreateContactPage()));
                          },
                        ),
                  ),
            ),
          ),
        ),
      );
}

class ContactDetailsFlow extends StatefulWidget {
  const ContactDetailsFlow({super.key, required this.profile});

  final ContactProfile profile;

  static Future<void> open(BuildContext context, ContactProfile profile) =>
      showCupertinoModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ContactDetailsFlow(profile: profile),
      );

  @override
  State<ContactDetailsFlow> createState() => _ContactDetailsFlowState();
}

class _ContactDetailsFlowState extends State<ContactDetailsFlow> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) =>
      BlocProvider<ContactDetailsCubit>(
        create: (_) =>
        getIt.get<ContactDetailsCubit>(param1: widget.profile)
          ..resolveAliases(),
        child: NavigatorPopHandler(
          onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            child: Navigator(
              key: _navigatorKey,
              onGenerateRoute: (_) => sheetPageRoute((_) => const ContactDetailsPage()),
            ),
          ),
        ),
      );
}
