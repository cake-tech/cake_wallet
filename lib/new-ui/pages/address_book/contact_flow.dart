import "package:cake_wallet/di.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/pages/address_book/address_lookup_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_details_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/create_contact_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_flow.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_details/contact_details_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/new_contact/contact_draft_cubit.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

abstract final class NewContactFlow {
  static Future<void> open(BuildContext context) => showSheetFlow<void>(
    context,
    builder: (_) => BlocProvider<ContactDraftCubit>(
      create: (_) => getIt.get<ContactDraftCubit>(),
      child: SheetFlow(
        initialPage: (pageContext) => AddressLookupPage(
          onContinue: (selection) {
            pageContext.read<ContactDraftCubit>().addSelection(selection);
            Navigator.of(
              pageContext,
            ).pushReplacement(sheetPageRoute((_) => const CreateContactPage()));
          },
        ),
      ),
    ),
  );
}

abstract final class ContactDetailsFlow {
  static Future<void> open(BuildContext context, ContactProfile profile) => showSheetFlow<void>(
    context,
    builder: (_) => BlocProvider<ContactDetailsCubit>(
      create: (_) => getIt.get<ContactDetailsCubit>(param1: profile)..resolveAliases(),
      child: SheetFlow(initialPage: (_) => const ContactDetailsPage()),
    ),
  );
}
