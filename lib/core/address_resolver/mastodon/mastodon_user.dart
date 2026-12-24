class MastodonUser {
  String id;
  String username;
  String profileImageUrl;
  String acct;
  String note;

  /// Values of the name/value pairs shown on the profile, as HTML.
  List<String> fieldValues;

  MastodonUser({
    required this.id,
    required this.username,
    required this.profileImageUrl,
    required this.acct,
    required this.note,
    required this.fieldValues,
  });

  factory MastodonUser.fromJson(Map<String, dynamic> json) {
    return MastodonUser(
        id: json['id'] as String,
        username: json['username'] as String? ?? '',
        acct: json['acct'] as String,
        note: json['note'] as String,
        fieldValues: [
          for (final field in json["fields"] as List<dynamic>? ?? [])
            (field as Map<String, dynamic>)["value"] as String? ?? "",
        ],
        profileImageUrl: json['avatar'] as String? ?? '');
  }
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
