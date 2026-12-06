import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mota/services/apk_install_service.dart';
import 'package:mota/services/update_checker.dart';

void main() {
  group('APK 完整性校验（彻底整治 zip 无法安装）', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('apk_verify_test');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<File> write(String name, List<int> bytes) =>
        File('${dir.path}${Platform.pathSeparator}$name').writeAsBytes(bytes);

    test('合法 APK（ZIP 头 + 大小 + SHA256 匹配）通过', () async {
      final content = <int>[
        0x50, 0x4b, 0x03, 0x04, // ZIP 本地文件头
        ...utf8.encode('fake apk payload'),
      ];
      final file = await write('ok.apk', content);
      final hash = sha256.convert(content).toString();
      final result = await ApkInstallService.verifyApk(
        file,
        expectedSize: content.length,
        expectedSha256: hash,
      );
      expect(result.ok, isTrue, reason: result.detail);
      expect(result.actualSize, content.length);
      expect(result.actualSha256, hash);
    });

    test('HTML 页面（下载到了文叔叔分享页）被判为非法 APK', () async {
      final file = await write('page.bin', utf8.encode('<!DOCTYPE html><html>...'));
      final result = await ApkInstallService.verifyApk(file);
      expect(result.issue, ApkIntegrityIssue.notApk);
      expect(result.ok, isFalse);
    });

    test('zip 交付包若字节相同但 SHA256 不匹配则拒绝', () async {
      final file = await write('pkg.zip', <int>[
        0x50, 0x4b, 0x03, 0x04, ...utf8.encode('delivery bundle'),
      ]);
      final result = await ApkInstallService.verifyApk(
        file,
        expectedSha256: '0' * 64,
      );
      expect(result.issue, ApkIntegrityIssue.hashMismatch);
    });

    test('未下载完整（大小不符）被拒绝', () async {
      final file = await write('partial.apk', <int>[
        0x50, 0x4b, 0x03, 0x04, 1, 2, 3,
      ]);
      final result = await ApkInstallService.verifyApk(
        file,
        expectedSize: 9999,
      );
      expect(result.issue, ApkIntegrityIssue.sizeMismatch);
      expect(result.actualSize, 7);
    });

    test('空文件被拒绝', () async {
      final file = await write('empty.apk', <int>[]);
      final result = await ApkInstallService.verifyApk(file);
      expect(result.issue, ApkIntegrityIssue.empty);
    });

    test('不存在的路径被拒绝', () async {
      final result = await ApkInstallService.verifyApk(
        File('${dir.path}${Platform.pathSeparator}missing.apk'),
      );
      expect(result.issue, ApkIntegrityIssue.empty);
    });

    test('大小写混合的 SHA256 也能匹配', () async {
      final content = <int>[0x50, 0x4b, 0x03, 0x04, 9, 8, 7];
      final file = await write('upper.apk', content);
      final hash = sha256.convert(content).toString().toUpperCase();
      final result = await ApkInstallService.verifyApk(
        file,
        expectedSha256: hash,
      );
      expect(result.ok, isTrue);
    });
  });

  group('更新信息解析（新校验字段）', () {
    test('UpdateInfo 暴露完整性信息与镜像字段', () {
      const info = UpdateInfo(
        version: '3.2.0',
        downloadUrl: 'https://example.com/app.apk',
        releaseNotes: 'notes',
        sha256: 'abc',
        size: 190571678,
        mirrorUrl: 'https://example.com/mirror',
        mirrorNote: 'zip bundle',
      );
      expect(info.hasIntegrityInfo, isTrue);
      expect(info.size, 190571678);
      expect(info.mirrorUrl, 'https://example.com/mirror');
    });

    test('无校验字段时 hasIntegrityInfo 为 false', () {
      const info = UpdateInfo(
        version: '1.0.0',
        downloadUrl: 'https://example.com/app.apk',
        releaseNotes: '',
      );
      expect(info.hasIntegrityInfo, isFalse);
    });

    test('urlsFrom 返回主链接 + 派生加速镜像，且不含 HTML 镜像', () {
      const info = UpdateInfo(
        version: '3.2.0',
        downloadUrl: 'https://github.com/o/r/releases/download/v3.2.0/a.apk',
        releaseNotes: '',
        mirrorUrl: 'https://c.wss.ink/f/xxx',
      );
      final urls = ApkInstallService.urlsFrom(info);
      expect(urls.first, 'https://github.com/o/r/releases/download/v3.2.0/a.apk');
      expect(urls.length, greaterThan(1));
      expect(
        urls.any((u) => u.startsWith('https://ghfast.top/https://github.com/')),
        isTrue,
      );
      expect(urls.any((u) => u.contains('wss.ink')), isFalse);
    });

    test('非 GitHub 链接不派生镜像', () {
      const info = UpdateInfo(
        version: '1.0.0',
        downloadUrl: 'https://example.com/app.apk',
        releaseNotes: '',
      );
      expect(ApkInstallService.urlsFrom(info), ['https://example.com/app.apk']);
    });

    test('derive 只派生 release 下载路径', () {
      expect(
        AppApkUrls.derive(
          'https://github.com/o/r/releases/download/v1/a.apk',
          'https://mirror/',
        ),
        'https://mirror/o/r/releases/download/v1/a.apk',
      );
      expect(
        AppApkUrls.derive('https://github.com/o/r', 'https://mirror/'),
        isNull,
      );
    });
  });
}
