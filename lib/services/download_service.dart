import 'dart:io';

import 'package:dio/dio.dart';

import 'storage_service.dart';

/// 模型下载服务（单例）
///
/// - 从 GGUF 直链（hf-mirror.com 等）下载到 <app documents>/models/<id>.gguf
/// - 先写 .tmp 临时文件，完成后 rename，保证不会出现"半个文件"被当成已下载
/// - 支持进度回调与取消
class DownloadService {
  DownloadService._();

  static final DownloadService instance = DownloadService._();

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 30),
    ),
  );

  final _cancelTokens = <String, CancelToken>{};

  bool isDownloading(String id) => _cancelTokens.containsKey(id);

  /// 下载一个模型。成功返回 true，失败抛异常，取消返回 false。
  ///
  /// [projectorUrl] 非空且 [downloadProjector] 为 true 时，主模型下载完成后
  /// 再下载多模态投影器（OCR / ASR / TTS 类模型必需），存为 `<id>.mmproj.gguf`。
  ///
  /// [downloadProjector] 为 false 时只下载主模型：
  /// - 进度按 0~100% 全量分配，不留投影器的 10%；
  /// - 主模型已标记下载完成，用户可稍后用 [downloadProjectorOnly] 单独补装。
  Future<bool> download({
    required String id,
    required String url,
    void Function(double progress)? onProgress,
    String? projectorUrl,
    bool downloadProjector = true,
  }) async {
    if (_cancelTokens.containsKey(id)) return false;

    final wantProjector = downloadProjector &&
        projectorUrl != null &&
        projectorUrl.isNotEmpty;
    final savePath = await StorageService.to.localPathFor(id);
    final tmpPath = '$savePath.tmp';
    final cancelToken = CancelToken();
    _cancelTokens[id] = cancelToken;

    try {
      await _dio.download(
        url,
        tmpPath,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          // 带投影器时：主文件占 90% 进度，投影器占 10%；否则主文件占满 100%
          final factor = wantProjector ? 0.9 : 1.0;
          if (total > 0) {
            onProgress?.call(received / total * factor);
          }
        },
      );

      // 完整性兜底：空文件视为失败
      final tmpFile = File(tmpPath);
      if (!await tmpFile.exists() || await tmpFile.length() == 0) {
        throw Exception('下载文件为空');
      }

      // 原子完成：主模型先落库，投影器失败也不牵连主模型
      await tmpFile.rename(savePath);
      await StorageService.to.markDownloaded(id, savePath);

      if (wantProjector) {
        onProgress?.call(0.9);
        await _downloadProjectorFile(
          id,
          projectorUrl,
          cancelToken,
          onProgress: (p) => onProgress?.call(0.9 + p * 0.1),
        );
      }
      onProgress?.call(1.0);
      return true;
    } catch (e) {
      // 清理残留的临时文件（主模型 + 投影器）
      final tmpFile = File(tmpPath);
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }
      final projectorPath = await StorageService.to.localProjectorPathFor(id);
      final projectorTmp = File('$projectorPath.tmp');
      if (await projectorTmp.exists()) {
        await projectorTmp.delete();
      }
      rethrow;
    } finally {
      _cancelTokens.remove(id);
    }
  }

  /// 单独下载/补装多模态投影器（主模型已下载但当初选择跳过时使用）。
  ///
  /// 使用独立的取消键 `proj:<id>`，不与主模型下载互相占用。
  Future<bool> downloadProjectorOnly({
    required String id,
    required String url,
    void Function(double progress)? onProgress,
  }) async {
    final key = 'proj:$id';
    if (_cancelTokens.containsKey(key)) return false;
    final cancelToken = CancelToken();
    _cancelTokens[key] = cancelToken;

    try {
      await _downloadProjectorFile(id, url, cancelToken, onProgress: onProgress);
      onProgress?.call(1.0);
      return true;
    } catch (e) {
      final projectorPath = await StorageService.to.localProjectorPathFor(id);
      final projectorTmp = File('$projectorPath.tmp');
      if (await projectorTmp.exists()) {
        await projectorTmp.delete();
      }
      rethrow;
    } finally {
      _cancelTokens.remove(key);
    }
  }

  /// 投影器下载到 `<id>.mmproj.gguf.tmp` 后原子 rename，空文件视为失败。
  Future<void> _downloadProjectorFile(
    String id,
    String url,
    CancelToken cancelToken, {
    void Function(double progress)? onProgress,
  }) async {
    final projectorPath = await StorageService.to.localProjectorPathFor(id);
    await _dio.download(
      url,
      '$projectorPath.tmp',
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        if (total > 0) onProgress?.call(received / total);
      },
    );
    final projectorTmp = File('$projectorPath.tmp');
    if (!await projectorTmp.exists() || await projectorTmp.length() == 0) {
      throw Exception('投影器文件为空');
    }
    await projectorTmp.rename(projectorPath);
  }

  /// 取消下载（同时取消可能在进行中的投影器下载）
  void cancel(String id) {
    _cancelTokens[id]?.cancel('用户取消了下载');
    _cancelTokens['proj:$id']?.cancel('用户取消了下载');
  }

  /// 是否正在补装投影器
  bool isDownloadingProjector(String id) =>
      _cancelTokens.containsKey('proj:$id');

  /// 删除本地模型文件与下载记录（含投影器文件）
  Future<void> delete(String id) async {
    final path = await StorageService.to.localPathFor(id);
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
    final projectorPath = await StorageService.to.localProjectorPathFor(id);
    final projectorFile = File(projectorPath);
    if (await projectorFile.exists()) {
      await projectorFile.delete();
    }
    await StorageService.to.removeDownload(id);
  }
}
