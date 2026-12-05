import "dart:async";

import "package:cake_wallet/core/contact_service.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/services/contact_lookup_service.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter_bloc/flutter_bloc.dart";

part "contact_details_state.dart";

class ContactDetailsCubit extends Cubit<ContactDetailsState> {
  ContactDetailsCubit(ContactProfile profile, this._contactService, this._lookupService)
      : super(ContactDetailsState(profile: profile)) {
    _subscription = _contactService.changes.listen((_) => _reloadProfile());
  }

  final ContactService _contactService;
  final ContactLookupService _lookupService;
  late final StreamSubscription<void> _subscription;

  int _resolveGeneration = 0;

  Future<void> resolveAliases() async {
    final aliases = state.profile.aliases;
    if (aliases.isEmpty) return;

    final generation = ++_resolveGeneration;
    emit(state.copyWith(
      aliasStatus: {for (final a in aliases) a.id: AliasResolveStatus.resolving},
    ));

    await Future.wait(aliases.map((alias) => _resolve(alias, generation)));
  }

  Future<void> _resolve(ContactAlias alias, int generation) async {
    AliasSelection? match;
    try {
      final result = await _lookupService.lookup(alias.handle);
      match = [for (var i = 0; i < result.optionCount; i++) result.selectionAt(i)]
          .whereType<AliasSelection>()
          .where((s) => s.source == alias.source)
          .firstOrNull;
    } catch (e, s) {
      printV("ContactDetailsCubit: resolving ${alias.source.label} ${alias.handle} failed: $e\n$s");
    }

    if (isClosed || generation != _resolveGeneration) return;

    emit(state.copyWith(
      resolved: {
        ...state.resolved,
        if (match != null) alias.id: match,
      },
      aliasStatus: {
        ...state.aliasStatus,
        alias.id: match == null ? AliasResolveStatus.failed : AliasResolveStatus.resolved,
      },
    ));
  }

  Future<void> _reloadProfile() async {
    try {
      final profiles = await _contactService.loadProfiles();
      if (isClosed) return;

      final updated = profiles.where((p) => p.id == state.profile.id).firstOrNull;
      if (updated == null) {
        emit(state.copyWith(isDeleted: true));
        return;
      }

      final aliasesChanged = !_sameAliases(state.profile.aliases, updated.aliases);
      emit(state.copyWith(profile: updated));
      if (aliasesChanged) unawaited(resolveAliases());
    } catch (e, s) {
      printV("ContactDetailsCubit: reload failed: $e\n$s");
    }
  }

  bool _sameAliases(List<ContactAlias> a, List<ContactAlias> b) =>
      a.length == b.length && a.every((x) => b.any((y) => y.id == x.id));

  @override
  Future<void> close() async {
    await _subscription.cancel();
    return super.close();
  }
}