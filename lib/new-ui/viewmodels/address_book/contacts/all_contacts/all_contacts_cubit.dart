import "dart:async";

import "package:cake_wallet/core/contact_service.dart";
import "package:cake_wallet/entities/contact.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter_bloc/flutter_bloc.dart";

part "all_contacts_state.dart";

class AllContactsCubit extends Cubit<AllContactsState> {
  AllContactsCubit(this._contactService) : super(const AllContactsState()) {
    _subscription = _contactService.changes.listen((_) => load());
  }

  final ContactService _contactService;
  late final StreamSubscription<void> _subscription;

  int _loadGeneration = 0;

  Future<void> load() async {
    final generation = ++_loadGeneration;

    try {
      final profiles = await _contactService.loadProfiles();
      final unlinked = await _contactService.loadUnlinkedContacts();
      if (isClosed || generation != _loadGeneration) return;

      emit(
        AllContactsState(
          status: AllContactsStatus.ready,
          entries: [...profiles.map(ProfileEntry.new), ...unlinked.map(LegacyContactEntry.new)],
        ),
      );
    } catch (e, s) {
      printV("AllContactsCubit.load failed: $e\n$s");
      if (isClosed || generation != _loadGeneration) return;
      emit(state.copyWith(status: AllContactsStatus.failed));
    }
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    return super.close();
  }
}
