part of "contact_edit_cubit.dart";

enum ContactEditStatus { editing, saving, deleting, failed }

final class EditAddress {
  const EditAddress({required this.currency, required this.address, this.id = 0});

  final int id;
  final CryptoCurrency currency;
  final String address;

  EditAddress copyWith({CryptoCurrency? currency, String? address}) =>
      EditAddress(id: id, currency: currency ?? this.currency, address: address ?? this.address);
}

final class ContactEditState {
  const ContactEditState({
    required this.profileId,
    required this.name,
    this.imageUrl,
    this.aliases = const [],
    this.addresses = const [],
    this.status = ContactEditStatus.editing,
  });

  factory ContactEditState.fromProfile(ContactProfile profile) => ContactEditState(
    profileId: profile.id,
    name: profile.name,
    imageUrl: profile.imageUrl,
    aliases: [for (final a in profile.aliases) ContactAlias(source: a.source, handle: a.handle)],
    addresses: [
      for (final c in profile.addresses)
        EditAddress(id: c.id, currency: c.type, address: c.address),
    ],
  );

  final int profileId;
  final String name;
  final String? imageUrl;
  final List<ContactAlias> aliases;
  final List<EditAddress> addresses;
  final ContactEditStatus status;

  bool get isBusy => status == ContactEditStatus.saving || status == ContactEditStatus.deleting;

  bool get canSave =>
      !isBusy && name.trim().isNotEmpty && (aliases.isNotEmpty || addresses.isNotEmpty);

  ContactEditState copyWith({
    String? name,
    String? Function()? imageUrl,
    List<ContactAlias>? aliases,
    List<EditAddress>? addresses,
    ContactEditStatus? status,
  }) => ContactEditState(
    profileId: profileId,
    name: name ?? this.name,
    imageUrl: imageUrl != null ? imageUrl() : this.imageUrl,
    aliases: aliases ?? this.aliases,
    addresses: addresses ?? this.addresses,
    status: status ?? this.status,
  );
}
