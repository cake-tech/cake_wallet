part of "all_contacts_cubit.dart";

enum AllContactsStatus { loading, ready, failed }

sealed class ContactEntry {
  const ContactEntry();

  String get name;
}

final class ProfileEntry extends ContactEntry {
  const ProfileEntry(this.profile);

  final ContactProfile profile;

  @override
  String get name => profile.name;

  String? get imageUrl => profile.imageUrl;
}

final class LegacyContactEntry extends ContactEntry {
  const LegacyContactEntry(this.contact);

  final Contact contact;

  @override
  String get name => contact.name;
}

final class AllContactsState {
  const AllContactsState({this.status = AllContactsStatus.loading, this.entries = const []});

  final AllContactsStatus status;
  final List<ContactEntry> entries;

  AllContactsState copyWith({AllContactsStatus? status, List<ContactEntry>? entries}) =>
      AllContactsState(status: status ?? this.status, entries: entries ?? this.entries);
}
