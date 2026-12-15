import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const _latestReleaseApi =
    'https://api.github.com/repos/BangGrey/love-alarm-app/releases/latest';

class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.releaseUrl,
    this.apkUrl,
    this.notes = '',
  });

  final String version;
  final String releaseUrl;
  final String? apkUrl;
  final String notes;

  String get downloadUrl => apkUrl ?? releaseUrl;
}

Future<UpdateRelease?> findAppUpdate() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(Uri.parse(_latestReleaseApi));
    request.headers
      ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
      ..set(HttpHeaders.userAgentHeader, 'LoveAlarm-App');
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != HttpStatus.ok) return null;

    final payload = jsonDecode(await response.transform(utf8.decoder).join());
    if (payload is! Map<String, dynamic> ||
        payload['draft'] == true ||
        payload['prerelease'] == true) {
      return null;
    }

    final tag = (payload['tag_name'] as String?)?.trim();
    final releaseUrl = payload['html_url'] as String?;
    if (tag == null || tag.isEmpty || releaseUrl == null) return null;

    final latestVersion = tag.replaceFirst(RegExp(r'^[vV]'), '');
    final packageInfo = await PackageInfo.fromPlatform();
    if (_compareVersions(latestVersion, packageInfo.version) <= 0) return null;

    final assets = payload['assets'];
    String? apkUrl;
    if (assets is List) {
      for (final asset in assets.whereType<Map<String, dynamic>>()) {
        final name = asset['name'];
        final url = asset['browser_download_url'];
        if (name is String &&
            name.toLowerCase().endsWith('.apk') &&
            url is String) {
          apkUrl = url;
          break;
        }
      }
    }

    return UpdateRelease(
      version: latestVersion,
      releaseUrl: releaseUrl,
      apkUrl: apkUrl,
      notes: (payload['body'] as String? ?? '').trim(),
    );
  } on Exception {
    return null;
  } finally {
    client.close(force: true);
  }
}

int _compareVersions(String left, String right) {
  final leftParts = _versionParts(left);
  final rightParts = _versionParts(right);
  for (var i = 0; i < 3; i++) {
    final comparison = leftParts[i].compareTo(rightParts[i]);
    if (comparison != 0) return comparison;
  }
  return 0;
}

List<int> _versionParts(String version) {
  final core = version.split('+').first.split('-').first;
  final parts = core.split('.');
  return List<int>.generate(3, (index) {
    if (index >= parts.length) return 0;
    return int.tryParse(parts[index]) ?? 0;
  });
}

class UpdateBanner extends StatelessWidget {
  const UpdateBanner({
    super.key,
    required this.release,
    required this.onDismiss,
  });

  final UpdateRelease release;
  final VoidCallback onDismiss;

  Future<void> _openUpdate() async {
    final uri = Uri.tryParse(release.downloadUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) => Material(
        elevation: 8,
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFFFFEEF2),
                child: Icon(Icons.system_update_alt_rounded,
                    color: Color(0xFFEF6288)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Pembaruan Love Alarm tersedia (${release.version})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Ketuk Perbarui untuk membuka unduhan.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF777383)),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: onDismiss, child: const Text('Nanti')),
              FilledButton(
                  onPressed: _openUpdate, child: const Text('Perbarui')),
            ],
          ),
        ),
      );
}
