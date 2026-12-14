import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/entities/contact.dart";
import "package:cw_core/db/sqlite.dart";
import "package:sqflite/sqflite.dart";

class ContactAlias {
  ContactAlias({required this.source, required this.handle, this.id = 0, this.profileId = 0});

  int id;
  int profileId;
  final AddressSource source;
  final String handle;

  static const tableName = "ContactAlias";
  static const selfIdColumn = "aliasId";

  Map<String, dynamic> toJson() => {
    "profileId": profileId,
    "source": source.name,
    "handle": handle,
  };

  static ContactAlias? fromJson(Map<String, dynamic> json) {
    final source = AddressSource.values.asNameMap()[json["source"] as String];
    if (source == null) return null;

    return ContactAlias(
      id: json[selfIdColumn] as int,
      profileId: json["profileId"] as int,
      source: source,
      handle: json["handle"] as String,
    );
  }
}

class ContactProfile {
  ContactProfile({
    required this.name,
    this.id = 0,
    this.imageUrl,
    this.sortOrder = 0,
    DateTime? lastChange,
    List<Contact>? addresses,
    List<ContactAlias>? aliases,
  }) : lastChange = lastChange ?? DateTime.now(),
       addresses = addresses ?? [],
       aliases = aliases ?? [];

  factory ContactProfile._fromJson(Map<String, dynamic> json) => ContactProfile(
    id: json[selfIdColumn] as int,
    name: json["name"] as String,
    imageUrl: json["imageUrl"] as String?,
    sortOrder: json["sortOrder"] as int,
    lastChange: DateTime.fromMillisecondsSinceEpoch(json["lastChange"] as int),
  );

  int id;
  String name;
  String? imageUrl;
  int sortOrder;
  DateTime lastChange;
  final List<Contact> addresses;
  final List<ContactAlias> aliases;

  static const tableName = "ContactProfile";
  static const selfIdColumn = "profileId";

  static Future<ContactProfile> create({
    required String name,
    required List<Contact> addresses,
    required List<ContactAlias> aliases,
    String? imageUrl,
  }) {
    final now = DateTime.now();

    return db!.transaction((txn) async {
      final profile = ContactProfile(
        name: name,
        imageUrl: imageUrl,
        sortOrder: await _nextSortOrder(txn, tableName),
        lastChange: now,
      );

      profile.id = await txn.insert(tableName, {
        "name": profile.name,
        "imageUrl": profile.imageUrl,
        "sortOrder": profile.sortOrder,
        "lastChange": now.millisecondsSinceEpoch,
      });

      var contactOrder = await _nextSortOrder(txn, Contact.tableName);
      for (final contact in addresses) {
        contact
          ..profileId = profile.id
          ..name = name
          ..sortOrder = contactOrder++
          ..lastChange = now;
        final json = contact.toJson()..remove(Contact.selfIdColumn);
        contact.id = await txn.insert(Contact.tableName, json);
        profile.addresses.add(contact);
      }

      for (final alias in aliases) {
        alias.profileId = profile.id;
        alias.id = await txn.insert(
          ContactAlias.tableName,
          alias.toJson(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        profile.aliases.add(alias);
      }

      return profile;
    });
  }

  static Future<List<ContactProfile>> getAll() async {
    final rows = await db!.query(tableName, orderBy: "sortOrder");
    if (rows.isEmpty) return const [];

    final profiles = rows.map(ContactProfile._fromJson).toList();
    final byId = {for (final p in profiles) p.id: p};

    final aliasRows = await db!.query(ContactAlias.tableName, orderBy: ContactAlias.selfIdColumn);
    for (final row in aliasRows) {
      final alias = ContactAlias.fromJson(row);
      if (alias != null) {
        byId[alias.profileId]?.aliases.add(alias);
      }
    }

    final linked = await Contact.selectList("profileId IS NOT NULL", []);
    for (final contact in linked) {
      byId[contact.profileId]?.addresses.add(contact);
    }

    return profiles;
  }

  /// Writes [profile] as the new state: updates kept addresses, inserts new ones (id 0),
  /// deletes removed ones, and replaces aliases. One transaction.
  static Future<void> update(ContactProfile profile) {
    final now = DateTime.now();

    return db!.transaction((txn) async {
      await txn.update(
        tableName,
        {
          "name": profile.name,
          "imageUrl": profile.imageUrl,
          "lastChange": now.millisecondsSinceEpoch,
        },
        where: "$selfIdColumn = ?",
        whereArgs: [profile.id],
      );

      final keptIds = [for (final c in profile.addresses) if (c.isSaved) c.id];
      await txn.delete(
        Contact.tableName,
        where: keptIds.isEmpty
            ? "profileId = ?"
            : "profileId = ? AND ${Contact.selfIdColumn} NOT IN (${List.filled(keptIds.length, "?").join(",")})",
        whereArgs: [profile.id, ...keptIds],
      );

      var nextOrder = await _nextSortOrder(txn, Contact.tableName);
      for (final contact in profile.addresses) {
        contact
          ..profileId = profile.id
          ..name = profile.name
          ..lastChange = now;

        if (contact.isSaved) {
          // sortOrder is left untouched so the legacy list keeps its custom order.
          await txn.update(
            Contact.tableName,
            {
              "name": contact.name,
              "address": contact.address,
              "currencyRaw": contact.currencyRaw,
              "lastChange": now.millisecondsSinceEpoch,
            },
            where: "${Contact.selfIdColumn} = ?",
            whereArgs: [contact.id],
          );
        } else {
          contact.sortOrder = nextOrder++;
          final json = contact.toJson()..remove(Contact.selfIdColumn);
          contact.id = await txn.insert(Contact.tableName, json);
        }
      }

      await txn.delete(ContactAlias.tableName, where: "profileId = ?", whereArgs: [profile.id]);
      for (final alias in profile.aliases) {
        alias.profileId = profile.id;
        alias.id = await txn.insert(
          ContactAlias.tableName,
          alias.toJson(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  static Future<void> delete(int profileId) => db!.transaction((txn) async {
    await txn.delete(Contact.tableName, where: "profileId = ?", whereArgs: [profileId]);
    await txn.delete(ContactAlias.tableName, where: "profileId = ?", whereArgs: [profileId]);
    await txn.delete(tableName, where: "$selfIdColumn = ?", whereArgs: [profileId]);
  });

  static Future<int> _nextSortOrder(Transaction txn, String table) async {
    final rows = await txn.rawQuery("SELECT COALESCE(MAX(sortOrder), -1) + 1 AS next FROM $table");
    return rows.first["next"]! as int;
  }
}
