import 'dart:convert';

import 'package:ride_tracking_app/core/api/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the signed-in rider and their API token between launches.
class SessionStore {
  SessionStore(this._prefs);

  static const _tokenKey = 'auth_token';
  static const _riderKey = 'auth_rider';

  final SharedPreferences _prefs;

  String? get token => _prefs.getString(_tokenKey);

  Rider? get rider {
    final raw = _prefs.getString(_riderKey);
    if (raw == null) return null;
    try {
      return Rider.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<void> save(AuthSession session) async {
    await _prefs.setString(_tokenKey, session.token);
    await _prefs.setString(_riderKey, jsonEncode(session.rider.toJson()));
  }

  Future<void> clear() async {
    await _prefs.remove(_tokenKey);
    await _prefs.remove(_riderKey);
  }
}
