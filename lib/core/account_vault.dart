import 'dart:convert';

/// 设置中的账号摘要，不含登录凭据。
class AccountProfile {
  const AccountProfile(this.id, this.name, this.avatarUrl);
  factory AccountProfile.fromJson(Map<String, dynamic> user) => AccountProfile(
    user['id'] as String,
    user['name'] as String? ?? '',
    user['avatarUrl'] as String? ?? '',
  );
  final String id, name, avatarUrl;
}

/// 账号索引与凭据作为一条记录写入系统安全存储。
class AccountVault {
  const AccountVault({this.activeId, this.sessions = const {}, this.legacy});

  factory AccountVault.decode(String value) {
    final data = jsonDecode(value) as Map<String, dynamic>;
    if (data['version'] != 1) throw const FormatException();
    final sessions = <String, ({AccountProfile profile, String token})>{};
    for (final entry
        in (data['sessions'] as List).cast<Map<String, dynamic>>()) {
      final profile = AccountProfile.fromJson(entry);
      final token = entry['token'] as String;
      if (profile.id.isEmpty ||
          token.isEmpty ||
          sessions.containsKey(profile.id)) {
        throw const FormatException();
      }
      sessions[profile.id] = (profile: profile, token: token);
    }
    final active = data['activeId'] as String?;
    if (active == null ? sessions.isNotEmpty : !sessions.containsKey(active)) {
      throw const FormatException();
    }
    return AccountVault(activeId: active, sessions: sessions);
  }

  final String? activeId;
  final Map<String, ({AccountProfile profile, String token})> sessions;
  final String? legacy;
  String? get activeToken => sessions[activeId]?.token ?? legacy;

  AccountVault activate(AccountProfile profile, String token) => AccountVault(
    activeId: profile.id,
    sessions: {...sessions, profile.id: (profile: profile, token: token)},
  );

  AccountVault remove(String? id) {
    final kept = {...sessions}..remove(id);
    return AccountVault(
      activeId: id == activeId ? kept.keys.firstOrNull : activeId,
      sessions: kept,
    );
  }

  String encode() => jsonEncode({
    'version': 1,
    'activeId': activeId,
    'sessions': [
      for (final s in sessions.values)
        {
          'id': s.profile.id,
          'name': s.profile.name,
          'avatarUrl': s.profile.avatarUrl,
          'token': s.token,
        },
    ],
  });
}
