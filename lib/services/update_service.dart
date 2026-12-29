import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.releaseNotes,
    required this.apkUrl,
    required this.apkName,
    required this.apkSizeBytes,
  });

  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final String releaseNotes;
  final String apkUrl;
  final String apkName;
  final int apkSizeBytes;
}

class UpdateService {
  static const String githubOwner = 'Tepille3';
  static const String githubRepo = 'bcv-monitor-app';
  static const String latestReleaseUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  /// Compares two semantic version strings (e.g. `v1.2.0` vs `1.1.9`).
  /// Returns `> 0` if [a] is newer than [b], `< 0` if older, `0` if equal.
  static int compareVersions(String a, String b) {
    List<int> parse(String v) {
      final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final mainPart = clean.split(RegExp(r'[-+]')).first;
      return mainPart
          .split('.')
          .map((seg) => int.tryParse(seg) ?? 0)
          .toList();
    }

    final pa = parse(a);
    final pb = parse(b);
    final maxLen = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Checks GitHub Releases for a newer Android APK.
  /// Returns `null` on non-Android platforms, errors, or when already up to date.
  Future<AppUpdateInfo?> checkForUpdate() async {
    if (!Platform.isAndroid) return null;

    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;

      final response = await http
          .get(
            Uri.parse(latestReleaseUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'MonitorBCV/$githubRepo',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final tagName = (data['tag_name'] ?? '').toString().trim();
      if (tagName.isEmpty) return null;

      final latestVersion = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      if (compareVersions(latestVersion, currentVersion) <= 0) {
        return null;
      }

      final assets = (data['assets'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((a) =>
              (a['name'] ?? '').toString().toLowerCase().endsWith('.apk'))
          .toList();

      if (assets.isEmpty) return null;

      // Prefer universal APK if multiple exist, otherwise first APK asset.
      final apkAsset = assets.firstWhere(
        (a) => !(a['name'] ?? '').toString().toLowerCase().contains('x86'),
        orElse: () => assets.first,
      );

      final apkUrl = (apkAsset['browser_download_url'] ?? '').toString();
      final apkName = (apkAsset['name'] ?? 'bcv-monitor-update.apk').toString();
      final apkSize = (apkAsset['size'] as num?)?.toInt() ?? 0;
      if (apkUrl.isEmpty) return null;

      return AppUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        tagName: tagName,
        releaseNotes: (data['body'] ?? '').toString().trim(),
        apkUrl: apkUrl,
        apkName: apkName,
        apkSizeBytes: apkSize,
      );
    } catch (_) {
      return null;
    }
  }

  /// Downloads the APK directly to the app's temporary directory and opens the
  /// native Android package installer.
  Future<OpenResult> downloadAndInstall(
    AppUpdateInfo info, {
    required void Function(double progress, int receivedBytes, int totalBytes)
        onProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final safeName = info.apkName.replaceAll(RegExp(r'[^\w.\-]'), '_');
    final file = File('${tempDir.path}/$safeName');

    if (await file.exists()) {
      await file.delete();
    }

    final client = http.Client();
    IOSink? sink;
    try {
      final request = http.Request('GET', Uri.parse(info.apkUrl))
        ..headers['User-Agent'] = 'MonitorBCV/$githubRepo';
      final response =
          await client.send(request).timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw HttpException(
          'Error al descargar la actualización (HTTP ${response.statusCode}).',
        );
      }

      final total = response.contentLength ?? info.apkSizeBytes;
      var received = 0;
      sink = file.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
        onProgress(progress, received, total);
      }

      await sink.flush();
      await sink.close();
      sink = null;

      return await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
    } catch (_) {
      await sink?.close();
      if (await file.exists()) {
        await file.delete();
      }
      rethrow;
    } finally {
      client.close();
    }
  }
}
