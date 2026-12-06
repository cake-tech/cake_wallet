part of "contact_details_cubit.dart";

enum AliasResolveStatus { resolving, resolved, failed }

final class ContactDetailsState {
  const ContactDetailsState({
    required this.profile,
    this.resolved = const {},
    this.aliasStatus = const {},
    this.isDeleted = false,
  });

  final ContactProfile profile;

  final Map<int, AliasSelection> resolved;
  final Map<int, AliasResolveStatus> aliasStatus;
  final bool isDeleted;

  bool get isResolving => aliasStatus.values.contains(AliasResolveStatus.resolving);

  AliasResolveStatus statusOf(ContactAlias alias) =>
      aliasStatus[alias.id] ?? AliasResolveStatus.resolving;

  int get addressCount => {
    for (final c in profile.addresses) "${c.currencyRaw}:${c.address}",
    for (final s in resolved.values)
      for (final e in s.addresses.entries) "${e.key.raw}:${e.value}",
  }.length;

  ContactDetailsState copyWith({
    ContactProfile? profile,
    Map<int, AliasSelection>? resolved,
    Map<int, AliasResolveStatus>? aliasStatus,
    bool? isDeleted,
  }) => ContactDetailsState(
    profile: profile ?? this.profile,
    resolved: resolved ?? this.resolved,
    aliasStatus: aliasStatus ?? this.aliasStatus,
    isDeleted: isDeleted ?? this.isDeleted,
  );
}
