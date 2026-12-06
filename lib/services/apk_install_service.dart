import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'update_checker.dart';

/// APK 完整性校验结果
enum ApkIntegrityIssue {
  none,
  empty,
  notApk,
  sizeMismatch,
  hashMismatch,
}

class ApkIntegrityResult {
  const ApkIntegrityResult({
    required this.issue,
    this.actualSize,
    this.actualSha256,
    this.detail,
  });

  final ApkIntegrityIssue issue;
  final int? actualSize;
  final String? actualSha256;
  final String? detail;

  bool get ok => issue == ApkIntegrityIssue.none;
}

/// APK 下载/安装服务
///
/// 彻底整治「下载得到 zip 无法安装」：
/// 1. 只接受裸 APK 直链，下载到固定 .apk 后缀的私有临时文件；
/// 2. 完成后强制校验 ZIP 魔数（APK 是 ZIP 容器）→ 大小 → SHA256，
///    任一项不符即判失败并删除文件，绝不把 zip 交付包/HTML 页面当安装包；
/// 3. 通过 FileProvider 授权 + ACTION_VIEW 拉起系统安装器。
class ApkInstallService {
  ApkInstallService._();

  static final ApkInstallService instance = ApkInstallService._();

  static const MethodChannel _channel = MethodChannel('com.mota.app/apk_installer');

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 30),
    ),
  );

  final _cancelTokens = <String, CancelToken>{};

  bool isDownloading(String key) => _cancelTokens.containsKey(key);

  void cancel(String key) {
    _cancelTokens[key]?.cancel('用户取消了下载');
  }

  /// 下载一个更新包，返回本地 .apk 文件；校验失败抛 [ApkIntegrityResult] 异常。
  ///
  /// [urls] 按顺序尝试，全部失败时抛最后一次异常。
  /// [install: false] 供单元测试只下载不调起安装。
  Future<File> download({
    required String version,
    required List<String> urls,
    String? expectedSha256,
    int? expectedSize,
    void Function(double progress)? onProgress,
  }) async {
    final cacheDir = await getTemporaryDirectory();
    final key = 'update-$version';
    final savePath = '${cacheDir.path}${Platform.pathSeparator}mota-$version.apk';
    final tmpPath = '$savePath.tmp';
    final cancelToken = CancelToken();
    _cancelTokens[key] = cancelToken;

    Object? lastError;
    try {
      for (final url in urls) {
        if (url.trim().isEmpty) continue;
        try {
          final tmpFile = File(tmpPath);
          if (await tmpFile.exists()) await tmpFile.delete();

          await _dio.download(
            url.trim(),
            tmpPath,
            cancelToken: cancelToken,
            onReceiveProgress: (received, total) {
              if (total > 0) onProgress?.call(received / total);
            },
          );

          final result = await verifyApk(
            File(tmpPath),
            expectedSize: expectedSize,
            expectedSha256: expectedSha256,
          );
          if (!result.ok) {
            final detail = result.detail ?? _issueText(result.issue);
            throw StateError('安装包校验失败：$detail');
          }

          final tmp = File(tmpPath);
          if (await tmp.exists()) await tmp.delete();
          await tmp.rename(savePath);
          onProgress?.call(1.0);
          return File(savePath);
        } catch (e) {
          lastError = e;
          final tmpFile = File(tmpPath);
          if (await tmpFile.exists()) await tmpFile.delete();
          if (cancelToken.isCancelled) rethrow;
          // 换下一个源重试
        }
      }
      throw lastError ?? StateError('没有可用的下载地址');
    } finally {
      _cancelTokens.remove(key);
    }
  }

  /// 校验文件是否为完整 APK。纯逻辑，便于单元测试。
  static Future<ApkIntegrityResult> verifyApk(
    File file, {
    int? expectedSize,
    String? expectedSha256,
  }) async {
    if (!await file.exists()) {
      return const ApkIntegrityResult(
        issue: ApkIntegrityIssue.empty,
        detail: '文件不存在',
      );
    }
    final length = await file.length();
    if (length == 0) {
      return const ApkIntegrityResult(
        issue: ApkIntegrityIssue.empty,
        detail: '文件为空',
      );
    }

    // APK 本质是 ZIP 容器，头 4 字节必须是 PK\x03\x04
    final raf = await file.open();
    try {
      final header = await raf.read(4);
      if (header.length != 4 ||
          header[0] != 0x50 ||
          header[1] != 0x4b ||
          header[2] != 0x03 ||
          header[3] != 0x04) {
        return ApkIntegrityResult(
          issue: ApkIntegrityIssue.notApk,
          actualSize: length,
          detail: '不是有效的 APK（可能下载到了网页或 zip 交付包）',
        );
      }
    } finally {
      await raf.close();
    }

    if (expectedSize != null && length != expectedSize) {
      return ApkIntegrityResult(
        issue: ApkIntegrityIssue.sizeMismatch,
        actualSize: length,
        detail: '文件大小不符：期望 $expectedSize 字节，实际 $length 字节（可能未下载完整）',
      );
    }

    String? sha256Hex;
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final digest = await sha256.bind(file.openRead()).first;
      sha256Hex = digest.toString().toLowerCase();
      if (sha256Hex != expectedSha256.toLowerCase().trim()) {
        return ApkIntegrityResult(
          issue: ApkIntegrityIssue.hashMismatch,
          actualSize: length,
          actualSha256: sha256Hex,
          detail: 'SHA256 校验失败：文件可能被替换或未下载完整',
        );
      }
    }

    return ApkIntegrityResult(
      issue: ApkIntegrityIssue.none,
      actualSize: length,
      actualSha256: sha256Hex,
    );
  }

  /// 调起系统安装器。Android 8+ 需 FileProvider 授权 content Uri。
  Future<bool> install(File apk) async {
    try {
      final ok = await _channel.invokeMethod<bool>('installApk', {
        'path': apk.path,
      });
      return ok ?? false;
    } on PlatformException catch (e) {
      throw StateError('调起安装器失败：${e.message}');
    } on MissingPluginException {
      throw StateError('当前平台不支持应用内安装，请用浏览器打开下载地址');
    }
  }

  /// 从更新信息中提取用于应用内下载的直链列表。
  /// 注意：mirror_url 是网页分享链接（HTML），不作为应用内下载源。
  /// 备用镜像从主链接自动派生（把 github.com 直链前缀换成加速镜像），
  /// 这样版本升级时无需改动代码。
  static List<String> urlsFrom(UpdateInfo info) {
    final primary = info.downloadUrl.trim();
    final urls = <String>[primary];
    final seen = <String>{primary};
    for (final mirror in AppApkUrls.mirrorPrefixes) {
      final derived = AppApkUrls.derive(primary, mirror);
      if (derived != null && seen.add(derived)) urls.add(derived);
    }
    return urls;
  }

  static String _issueText(ApkIntegrityIssue issue) {
    switch (issue) {
      case ApkIntegrityIssue.empty:
        return '文件为空';
      case ApkIntegrityIssue.notApk:
        return '不是有效的 APK';
      case ApkIntegrityIssue.sizeMismatch:
        return '文件大小不符';
      case ApkIntegrityIssue.hashMismatch:
        return 'SHA256 校验失败';
      case ApkIntegrityIssue.none:
        return '';
    }
  }
}

/// GitHub Release 加速镜像前缀（国内下载 GitHub 大文件容易中断）。
/// 从主链接自动派生，版本升级无需改代码；下载后统一走 SHA256/大小校验，
/// 镜像即使返回错误内容也会被拦截，安全可控。
/// 注意：只派生 github.com 的 release 直链，绝不派生文叔叔 HTML 分享页。
class AppApkUrls {
  AppApkUrls._();

  static const List<String> mirrorPrefixes = <String>[
    'https://ghfast.top/https://github.com/',
    'https://gh-proxy.com/https://github.com/',
  ];

  /// 若 [primary] 是 github.com 直链，派生出镜像链接；否则返回 null。
  static String? derive(String primary, String mirrorPrefix) {
    const gh = 'https://github.com/';
    if (!primary.startsWith(gh)) return null;
    final tail = primary.substring(gh.length);
    // 只放行 release 下载路径，避免把仓库主页等误当安装包镜像
    if (!tail.contains('/releases/download/')) return null;
    return '$mirrorPrefix$tail';
  }
}
