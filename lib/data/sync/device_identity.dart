import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// A stable per-install identifier used to attribute synced records to this
/// device. Generated once on first launch and stored in shared preferences;
/// survives reboots and app updates, resets on reinstall (acceptable for
/// this app since the server treats a new id as a fresh device).
class DeviceIdentity {
  static const _prefKey = 'sync_device_uuid';

  DeviceIdentity(this._prefs);

  final SharedPreferences _prefs;
  String? _cached;

  /// Returns this device's UUID, generating and persisting one on first call.
  String get uuid {
    final existing = _cached ?? _prefs.getString(_prefKey);
    if (existing != null) {
      _cached = existing;
      return existing;
    }
    final generated = _generateUuidV4();
    _cached = generated;
    _prefs.setString(_prefKey, generated);
    return generated;
  }

  /// RFC 4122 version-4 UUID from a cryptographically-seeded generator.
  static String _generateUuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}
