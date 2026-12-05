import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Result of the app update check.
class AppUpdateStatus {
  const AppUpdateStatus({
    required this.updateAvailable,
    required this.currentVersion,
    this.latestVersion,
    this.changelog,
    this.downloadUrl,
    this.isCritical = false,
  });

  /// Whether an update is available.
  final bool updateAvailable;

  /// Current app version (from package_info).
  final String currentVersion;

  /// Latest version from the server (null if check failed).
  final String? latestVersion;

  /// Changelog text (e.g., "- modified ...\n- fixed ...").
  final String? changelog;

  /// Download URL for the update.
  final String? downloadUrl;

  /// Whether this is a critical/security update.
  final bool isCritical;
}

/// Checks for app updates by calling a remote version endpoint.
///
/// Supports two formats:
/// 1. GitHub Releases API (default): https://api.github.com/repos/owner/repo/releases/latest
///    Expected fields: tag_name, body, assets[].browser_download_url, html_url
/// 2. Custom format (legacy):
///    ```json
///    {
///      "version": "1.0.4",
///      "changelog": "- modified ...\n- fixed ...",
///      "download_url": "https://...",
///      "critical": false
///    }
///    ```
class AppUpdateCheck {
  AppUpdateCheck({
    required this.currentVersion,
    required this.endpointUrl,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final String currentVersion;
  final String endpointUrl;
  final http.Client _httpClient;

  /// Evaluates whether an app update is available.
  ///
  /// Returns [AppUpdateStatus] with [updateAvailable] set to true if the
  /// server version is newer than the current version.
  Future<AppUpdateStatus> evaluate() async {
    try {
      final response = await _httpClient
          .get(
            Uri.parse(endpointUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'TindaTrack-App',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        return AppUpdateStatus(
          updateAvailable: false,
          currentVersion: currentVersion,
        );
      }

      final data = _parseResponse(response.body);
      if (data == null) {
        return AppUpdateStatus(
          updateAvailable: false,
          currentVersion: currentVersion,
        );
      }

      String? latestVersion;
      String? changelog;
      String? downloadUrl;
      bool isCritical = false;

      if (data.containsKey('tag_name')) {
        // GitHub Releases API format
        latestVersion = _extractVersionFromTag(data['tag_name'] as String?);
        changelog = data['body'] as String?;
        downloadUrl = _extractDownloadUrl(data);
      } else {
        // Custom format (legacy)
        latestVersion = data['version'] as String?;
        changelog = data['changelog'] as String?;
        downloadUrl = data['download_url'] as String?;
        isCritical = data['critical'] as bool? ?? false;
      }

      if (latestVersion == null) {
        return AppUpdateStatus(
          updateAvailable: false,
          currentVersion: currentVersion,
        );
      }

      final updateAvailable = _isNewerVersion(latestVersion, currentVersion);

      return AppUpdateStatus(
        updateAvailable: updateAvailable,
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        changelog: changelog,
        downloadUrl: downloadUrl,
        isCritical: isCritical,
      );
    } catch (_) {
      return AppUpdateStatus(
        updateAvailable: false,
        currentVersion: currentVersion,
      );
    }
  }

  /// Extracts version number from GitHub tag (e.g., "v1.0.4" -> "1.0.4").
  /// Strips build metadata (e.g., "1.0.4+5" -> "1.0.4") before parsing.
  String? _extractVersionFromTag(String? tag) {
    if (tag == null || tag.isEmpty) return null;
    final withoutPrefix = tag.startsWith(RegExp(r'^[vV]')) ? tag.substring(1) : tag;
    return withoutPrefix.split('+').first.trim();
  }

  /// Extracts download URL from GitHub release assets.
  /// Prefers APK assets, then falls back to the release page URL.
  String? _extractDownloadUrl(Map<String, dynamic> data) {
    final assets = data['assets'] as List<dynamic>?;
    if (assets != null) {
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = asset['name'] as String?;
          final url = asset['browser_download_url'] as String?;
          if (name != null && url != null && name.toLowerCase().endsWith('.apk')) {
            return url;
          }
        }
      }
      if (assets.isNotEmpty && assets.first is Map<String, dynamic>) {
        final firstAsset = assets.first as Map<String, dynamic>;
        return firstAsset['browser_download_url'] as String?;
      }
    }
    return data['html_url'] as String?;
  }

  /// Parses the JSON response using dart:convert.
  Map<String, dynamic>? _parseResponse(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Compares two semantic version strings (e.g., "1.0.3" vs "1.0.4").
  /// Returns true if [latest] is newer than [current].
  bool _isNewerVersion(String latest, String current) {
    final cleanLatest = latest.split('+').first.split('-').first;
    final cleanCurrent = current.split('+').first.split('-').first;

    final latestParts = cleanLatest.split('.').map(int.tryParse).toList();
    final currentParts = cleanCurrent.split('.').map(int.tryParse).toList();

    final maxLen = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;

    for (int i = 0; i < maxLen; i++) {
      final latestPart = i < latestParts.length ? (latestParts[i] ?? 0) : 0;
      final currentPart = i < currentParts.length ? (currentParts[i] ?? 0) : 0;

      if (latestPart > currentPart) return true;
      if (latestPart < currentPart) return false;
    }

    return false;
  }

  void dispose() {
    _httpClient.close();
  }
}