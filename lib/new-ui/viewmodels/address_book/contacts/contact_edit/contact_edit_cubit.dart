import "package:cake_wallet/core/contact_service.dart";
import "package:cake_wallet/entities/contact.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/services/address_network_service.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter_bloc/flutter_bloc.dart";

part "contact_edit_state.dart";

class ContactEditCubit extends Cubit<ContactEditState> {
  ContactEditCubit(ContactProfile profile, this._contactService, this._networkService)
    : super(ContactEditState.fromProfile(profile));

  final ContactService _contactService;
  final AddressNetworkService _networkService;

  void setName(String name) => emit(state.copyWith(name: name));

  void setImageUrl(String? imageUrl) => emit(state.copyWith(imageUrl: () => imageUrl));

  void removeAlias(int index) => emit(state.copyWith(aliases: [...state.aliases]..removeAt(index)));

  void removeAddress(int index) =>
      emit(state.copyWith(addresses: [...state.addresses]..removeAt(index)));

  List<CryptoCurrency> currencyOptions(int index) {
    final address = state.addresses[index];
    return {address.currency, ..._networkService.networksFor(address.address)}.toList();
  }

  void setAddressCurrency(int index, CryptoCurrency currency) =>
      _replaceAddressAt(index, state.addresses[index].copyWith(currency: currency));

  bool replaceAddress(int index, String address) {
    final trimmed = address.trim();
    final current = state.addresses[index];
    if (!_networkService.networksFor(trimmed).contains(current.currency)) return false;

    _replaceAddressAt(index, current.copyWith(address: trimmed));
    return true;
  }

  void addSelection(LookupSelection selection) {
    switch (selection) {
      case RawAddressSelection(:final address, :final currency):
        final exists = state.addresses.any((a) => a.currency == currency && a.address == address);
        if (exists) return;
        emit(
          state.copyWith(
            addresses: [
              ...state.addresses,
              EditAddress(currency: currency, address: address),
            ],
          ),
        );
      case AliasSelection():
        final exists = state.aliases.any(
          (a) => a.source == selection.source && a.handle == selection.handle,
        );
        if (exists) return;
        emit(
          state.copyWith(
            aliases: [
              ...state.aliases,
              ContactAlias(source: selection.source, handle: selection.handle),
            ],
          ),
        );
    }
  }

  Future<bool> save() async {
    if (!state.canSave) return false;
    emit(state.copyWith(status: ContactEditStatus.saving));

    final name = state.name.trim();
    try {
      await _contactService.updateProfile(
        ContactProfile(
          id: state.profileId,
          name: name,
          imageUrl: state.imageUrl,
          addresses: [
            for (final a in state.addresses)
              Contact(
                id: a.id,
                name: name,
                address: a.address,
                type: a.currency,
                profileId: state.profileId,
              ),
          ],
          aliases: [
            for (final a in state.aliases) ContactAlias(source: a.source, handle: a.handle),
          ],
        ),
      );
      if (!isClosed) emit(state.copyWith(status: ContactEditStatus.editing));
      return true;
    } catch (e, s) {
      printV("ContactEditCubit.save failed: $e\n$s");
      if (!isClosed) emit(state.copyWith(status: ContactEditStatus.failed));
      return false;
    }
  }

  Future<bool> delete() async {
    if (state.isBusy) return false;
    emit(state.copyWith(status: ContactEditStatus.deleting));

    try {
      final profiles = await _contactService.loadProfiles();
      final profile = profiles.where((p) => p.id == state.profileId).firstOrNull;
      if (profile != null) await _contactService.deleteProfile(profile);
      return true;
    } catch (e, s) {
      printV("ContactEditCubit.delete failed: $e\n$s");
      if (!isClosed) emit(state.copyWith(status: ContactEditStatus.failed));
      return false;
    }
  }

  void _replaceAddressAt(int index, EditAddress address) =>
      emit(state.copyWith(addresses: [...state.addresses]..[index] = address));
}
