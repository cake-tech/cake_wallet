class MastodonUser {
  String id;
  String username;
  String profileImageUrl;
  String acct;
  String note;

  /// The name/value pairs shown on the profile.
  List<MastodonProfileField> fields;

  MastodonUser({
    required this.id,
    required this.username,
    required this.profileImageUrl,
    required this.acct,
    required this.note,
    required this.fields,
  });

  factory MastodonUser.fromJson(Map<String, dynamic> json) {
    return MastodonUser(
        id: json['id'] as String,
        username: json['username'] as String? ?? '',
        acct: json['acct'] as String,
        note: json['note'] as String,
        fields: [
          for (final field in json["fields"] as List<dynamic>? ?? [])
            MastodonProfileField.fromJson(field as Map<String, dynamic>),
        ],
        profileImageUrl: json['avatar'] as String? ?? '');
  }
}

class MastodonProfileField {
  MastodonProfileField({required this.name, required this.value});

  factory MastodonProfileField.fromJson(Map<String, dynamic> json) => MastodonProfileField(
        name: json["name"] as String? ?? "",
        value: json["value"] as String? ?? "",
      );

  /// The label, as plain text.
  final String name;

  /// The value, as HTML.
  final String value;
}

class PinnedPost {
  final String id;
  final String content;

  PinnedPost({required this.id, required this.content});

  factory PinnedPost.fromJson(Map<String, dynamic> json) {
    return PinnedPost(
      id: json['id'] as String,
      content: json['content'] as String,
    );
  }
}
