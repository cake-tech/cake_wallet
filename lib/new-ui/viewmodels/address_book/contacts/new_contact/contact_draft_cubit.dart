import "package:bloc/bloc.dart";
import "package:cake_wallet/core/contact_service.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/utils/print_verbose.dart";

part "contact_draft_state.dart";

class ContactDraftCubit extends Cubit<ContactDraftState> {
  ContactDraftCubit(this._contactService) : super(const ContactDraftState());

  final ContactService _contactService;

  void setName(String name) => emit(state.copyWith(name: name));

  void addSelection(LookupSelection selection) {
    switch (selection) {
      case RawAddressSelection(:final address, :final currency):
        final entry = DraftAddress(currency: currency, address: address);
        if (state.addresses.any(entry.isSameAs)) return;
        emit(state.copyWith(addresses: [...state.addresses, entry]));

      case AliasSelection():
        if (state.aliases.any((a) => a.source == selection.source && a.query == selection.query)) {
          return;
        }
        emit(
          state.copyWith(
            aliases: [...state.aliases, selection],
            name: state.name.isEmpty ? selection.suggestedName : null,
            imageUrl: state.imageUrl == null ? selection.suggestedImageUrl : null,
          ),
        );
    }
  }

  void removeAddress(DraftAddress address) =>
      emit(state.copyWith(addresses: state.addresses.where((a) => !a.isSameAs(address)).toList()));

  Future<bool> save() async {
    if (!state.canSave) return false;
    emit(state.copyWith(status: DraftStatus.saving));

    try {
      await _contactService.createProfile(
        name: state.name.trim(),
        imageUrl: state.imageUrl,
        addresses: [for (final a in state.addresses) (currency: a.currency, address: a.address)],
        aliases: [for (final a in state.aliases) (source: a.source, handle: a.handle)],
      );
      if (isClosed) return true;
      emit(state.copyWith(status: DraftStatus.saved));
      return true;
    } catch (e, s) {
      printV("ContactDraftCubit.save failed: $e\n$s");
      if (!isClosed) emit(state.copyWith(status: DraftStatus.failed));
      return false;
    }
  }
}
