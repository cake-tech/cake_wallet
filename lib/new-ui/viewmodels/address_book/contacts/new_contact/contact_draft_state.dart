part of "contact_draft_cubit.dart";

class DraftAddress {
  const DraftAddress({required this.currency, required this.address});

  final CryptoCurrency currency;
  final String address;

  bool isSameAs(DraftAddress other) => currency == other.currency && address == other.address;
}

enum DraftStatus { editing, saving, saved, failed }

class ContactDraftState {
  const ContactDraftState({
    this.name = "",
    this.imageUrl,
    this.addresses = const [],
    this.aliases = const [],
    this.status = DraftStatus.editing,
  });

  final String name;
  final String? imageUrl;
  final List<DraftAddress> addresses;
  final List<AliasSelection> aliases;

  final DraftStatus status;

  bool get isSaving => status == DraftStatus.saving;

  bool get canSave =>
      name.trim().isNotEmpty && (addresses.isNotEmpty || aliases.isNotEmpty) && !isSaving;

  ContactDraftState copyWith({
    String? name,
    String? imageUrl,
    List<DraftAddress>? addresses,
    List<AliasSelection>? aliases,
    DraftStatus? status,
  }) => ContactDraftState(
    name: name ?? this.name,
    imageUrl: imageUrl ?? this.imageUrl,
    addresses: addresses ?? this.addresses,
    aliases: aliases ?? this.aliases,
    status: status ?? this.status,
  );
}
