import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/app_config.dart';

/// 远端版本信息（[AppConfig.updateUrls] 指向的 JSON 结构）
///
/// [downloadUrl] 必须是「裸 APK 直链」，即 content-type 为
/// application/vnd.android.package-archive、下载后文件名以 .apk 结尾。
/// 可选校验字段 [sha256]/[size] 用于下载完成后验证完整性（防止下载到
/// 半截文件或被替换成 zip 交付包）；[mirrorUrl] 为备用下载地址。
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.downloadUrl,
    required this.releaseNotes,
    this.sha256,
    this.size,
    this.mirrorUrl,
    this.mirrorNote,
  });

  final String version;
  final String downloadUrl;
  final String releaseNotes;
  final String? sha256;
  final int? size;
  final String? mirrorUrl;
  final String? mirrorNote;

  /// 是否存在可用于完整性校验的元数据
  bool get hasIntegrityInfo => sha256 != null || size != null;
}

/// 检查更新结果：info 与 reason 二选一
class UpdateCheckResult {
  const UpdateCheckResult({this.info, this.reason});

  final UpdateInfo? info;

  /// 失败原因（可直接展示给用户）
  final String? reason;

  bool get ok => info != null;
}

/// 检查更新服务：多源回退拉取版本 JSON 并与本地版本比较
class UpdateChecker {
  UpdateChecker._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: AppConfig.updateCheckTimeout,
      receiveTimeout: AppConfig.updateCheckTimeout,
      // CNB 的 404 会返回 HTML 但状态码 200：靠 JSON 解析失败兜底
      responseType: ResponseType.plain,
    ),
  );

  /// 拉取远端版本信息：逐源尝试，全部失败时返回带原因的结果
  static Future<UpdateCheckResult> check() async {
    // 更新源尚未配置（占位符未替换）：给出可行动的提示而非笼统"网络异常"
    if (!AppConfig.remoteConfigured) {
      return const UpdateCheckResult(reason: '更新源尚未配置：等待代码仓库创建后自动生效');
    }
    // 三个源并行拉取，取**版本最高**的一份：
    // 任一源（如国内镜像）未及时同步时，不会被旧版本挡住新版本提示
    final fetched = await Future.wait(
      AppConfig.updateUrls.map(_fetchOne),
    );
    final infos = fetched.whereType<UpdateInfo>().toList();
    if (infos.isEmpty) {
      return const UpdateCheckResult(reason: '所有更新源均不可达（网络受限或稍后再试）');
    }
    var best = infos.first;
    for (final info in infos.skip(1)) {
      if (isNewer(info.version, best.version)) best = info;
    }
    return UpdateCheckResult(info: best);
  }

  /// 拉取单个源；任何异常（超时/404/HTML/字段缺失）返回 null
  static Future<UpdateInfo?> _fetchOne(String url) async {
    try {
      final response = await _dio.get<String>(url);
      final raw = response.data;
      if (raw == null || raw.isEmpty) return null;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final version = json['version'] as String?;
      final downloadUrl = json['download_url'] as String?;
      if (version == null || version.isEmpty) return null;
      if (downloadUrl == null || downloadUrl.isEmpty) return null;
      final rawSize = json['size'];
      return UpdateInfo(
        version: version,
        downloadUrl: downloadUrl,
        releaseNotes: json['release_notes'] as String? ?? '',
        sha256: json['sha256'] as String?,
        size: rawSize is int
            ? rawSize
            : (rawSize is String ? int.tryParse(rawSize) : null),
        mirrorUrl: json['mirror_url'] as String?,
        mirrorNote: json['mirror_note'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// 兼容旧接口：只取结果
  static Future<UpdateInfo?> fetch() async => (await check()).info;

  /// 语义化版本比较：远端版本高于本地返回 true
  /// 兼容 'v' 前缀与非数字段（如 1.2.0-beta 按 1.2.0 处理）
  static bool isNewer(String remote, String current) {
    final r = _parse(remote);
    final c = _parse(current);
    for (var i = 0; i < 3; i++) {
      if (r[i] != c[i]) return r[i] > c[i];
    }
    return false;
  }

  static List<int> _parse(String version) {
    final cleaned = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final parts = cleaned.split(RegExp(r'[.\-+]'));
    final nums = <int>[];
    for (final part in parts.take(3)) {
      nums.add(int.tryParse(part) ?? 0);
    }
    while (nums.length < 3) {
      nums.add(0);
    }
    return nums;
  }
}
