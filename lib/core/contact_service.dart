import "dart:async";

import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/entities/contact.dart";
import "package:cake_wallet/entities/contact_record.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cw_core/crypto_currency.dart";
import "package:mobx/mobx.dart";

class ContactService {
  ContactService();

  final ObservableList<ContactRecord> contacts = ObservableList<ContactRecord>();
  final _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  Future<void>? _loading;
  bool _loaded = false;
  int _generation = 0;

  bool get isLoaded => _loaded;

  Future<void> ensureLoaded() => _loading ??= _load();

  void _notifyChanged() => _changes.add(null);

  void invalidate() {
    _generation++;
    _loading = null;
    _loaded = false;
    contacts.clear();
  }

  Future<List<ContactProfile>> loadProfiles() => ContactProfile.getAll();

  Future<List<Contact>> loadUnlinkedContacts() => Contact.selectList("profileId IS NULL", []);

  Future<ContactProfile> createProfile({
    required String name,
    String? imageUrl,
    List<({CryptoCurrency currency, String address})> addresses = const [],
    List<({AddressSource source, String handle})> aliases = const [],
  }) async {
    await ensureLoaded();

    final profile = await ContactProfile.create(
      name: name,
      imageUrl: imageUrl,
      addresses: [
        for (final a in addresses) Contact(name: name, address: a.address, type: a.currency),
      ],
      aliases: [for (final a in aliases) ContactAlias(source: a.source, handle: a.handle)],
    );

    contacts.addAll(profile.addresses.map(ContactRecord.new));
    _notifyChanged();
    return profile;
  }

  Future<void> updateProfile(ContactProfile profile) async {
    await ensureLoaded();
    await ContactProfile.update(profile);

    contacts
      ..removeWhere((record) => record.original.profileId == profile.id)
      ..addAll(profile.addresses.map(ContactRecord.new));
    _notifyChanged();
  }

  Future<void> deleteProfile(ContactProfile profile) async {
    await ContactProfile.delete(profile.id);
    final ids = profile.addresses.map((c) => c.id).toSet();
    contacts.removeWhere((record) => ids.contains(record.original.id));
    _notifyChanged();
  }

  Future<void> _load() async {
    final generation = _generation;
    try {
      final all = await Contact.getAll();
      if (generation != _generation) return;
      contacts
        ..clear()
        ..addAll(all.map(ContactRecord.new));
      _loaded = true;
    } catch (_) {
      if (generation == _generation) _loading = null;
      rethrow;
    }
  }

  Future<ContactRecord> add({
    required String name,
    required String address,
    required CryptoCurrency type,
    String displayName = "",
  }) async {
    await ensureLoaded();
    final record = ContactRecord(
      Contact(
        name: name,
        address: address,
        type: type,
        displayName: displayName,
        sortOrder: contacts.length,
      ),
    );

    await record.save();
    contacts.add(record);

    return record;
  }

  Future<void> update(ContactRecord record) async {
    await record.save();

    if (!contacts.contains(record)) {
      contacts.add(record);
    }
  }

  Future<void> delete(ContactRecord record) async {
    await record.delete();
    contacts.remove(record);
  }

  Future<void> reorder(List<Contact> ordered) async {
    await Contact.updateOrder(ordered);

    final positions = {for (final c in ordered) c.id: c.sortOrder};
    for (final record in contacts) {
      final position = positions[record.original.id];
      if (position != null) record.original.sortOrder = position;
    }

    contacts.sort((a, b) => a.original.sortOrder.compareTo(b.original.sortOrder));
  }
}
