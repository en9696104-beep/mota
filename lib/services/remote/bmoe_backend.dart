import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// BigMoeOnEdge（BMOE）后端接入。
///
/// BigMoeOnEdge 是基于 llama.cpp 的开源 MoE 专家流式推理引擎：
///   https://github.com/Helldez/BigMoeOnEdge
///   Copyright 2026 Helldez and contributors
///   Licensed under the Apache License, Version 2.0
///
/// MOTA **不复制其 C++ 实现**，只通过其 OpenAI 兼容 HTTP API 连接本机运行的
/// `bmoe-server`，由该服务真正完成专家卸载 / 流式加载。本文件仅负责：
/// 描述可选模式、生成启动命令、探测服务连通性。

/// 专家卸载模式（对应 bmoe-server 的启动参数）。
enum BmoeOffloadMode {
  /// 自动规划：测量机器与模型后自动决定缓存、线程、设备放置。
  auto,

  /// 专家流式 + 主机内存缓存：热点专家常驻 RAM，其余按需从磁盘读取。
  streamRam,

  /// 专家流式 + 显卡缓存：热点专家常驻显存，未命中从主机上传。
  streamDevice,

  /// 关闭专家流式，退化为普通 llama.cpp mmap（模型需整体放入内存）。
  mmap;

  static const Map<BmoeOffloadMode, String> _labels =
      <BmoeOffloadMode, String>{
    BmoeOffloadMode.auto: '自动规划（推荐）',
    BmoeOffloadMode.streamRam: '专家流式 · 内存缓存',
    BmoeOffloadMode.streamDevice: '专家流式 · 显卡缓存',
    BmoeOffloadMode.mmap: '关闭卸载 · 纯内存映射',
  };

  static const Map<BmoeOffloadMode, String> _descriptions =
      <BmoeOffloadMode, String>{
    BmoeOffloadMode.auto:
        'BMOE 自动测量机器与模型，决定专家缓存、线程与设备放置（--auto）。',
    BmoeOffloadMode.streamRam:
        '专家按需从磁盘流式读取，热点专家常驻内存（--moe-stream --cache-mb auto）。',
    BmoeOffloadMode.streamDevice:
        '热点专家缓存在显卡显存，未命中从主机上传（--moe-stream --device-cache-mb auto）。',
    BmoeOffloadMode.mmap:
        '退化为普通 llama.cpp mmap，不流式读取专家；模型需能整体放入内存。',
  };

  static const Map<BmoeOffloadMode, List<String>> _flags =
      <BmoeOffloadMode, List<String>>{
    BmoeOffloadMode.auto: <String>['--auto'],
    BmoeOffloadMode.streamRam: <String>['--moe-stream', '--cache-mb', 'auto'],
    BmoeOffloadMode.streamDevice: <String>[
      '--moe-stream',
      '--device-cache-mb',
      'auto',
    ],
    BmoeOffloadMode.mmap: <String>['--no-moe-stream'],
  };

  /// 中文显示名
  String get label => _labels[this]!;

  /// 说明文字
  String get description => _descriptions[this]!;

  /// 传给 bmoe-server 的启动参数
  List<String> get cliFlags => List<String>.unmodifiable(_flags[this]!);

  /// 是否启用专家流式加载
  bool get isStreaming => this != BmoeOffloadMode.mmap;

  /// 从持久化字符串还原；非法值回退为 auto。
  static BmoeOffloadMode fromName(String? name) {
    for (final mode in BmoeOffloadMode.values) {
      if (mode.name == name) return mode;
    }
    return BmoeOffloadMode.auto;
  }
}

/// BMOE 服务探测结果
class BmoeProbeResult {
  const BmoeProbeResult({
    required this.reachable,
    this.statusCode,
    this.message = '',
    this.modelId,
  });

  final bool reachable;
  final int? statusCode;
  final String message;

  /// 服务端当前加载的模型名（来自 /v1/models，可能需要 API Key）
  final String? modelId;
}

/// BMOE 后端工具：命令生成 / 地址推导 / 连通性探测
class BmoeBackend {
  BmoeBackend._();

  /// bmoe-server 默认监听端口
  static const int defaultPort = 8765;

  /// 建议的上下文长度（coding agent 场景需更大，如 65536）
  static const int defaultContext = 32768;

  /// BMOE 忽略 chat/completions 的 model 字段，占位填 local 即可
  static const String placeholderModel = 'local';

  /// 官方安装脚本（CLI: bmoe-server）
  static const String installCommand =
      'curl -fsSL https://github.com/Helldez/BigMoeOnEdge/releases/latest/'
      'download/install.sh | sh';

  static const String projectUrl = 'https://github.com/Helldez/BigMoeOnEdge';

  /// 合规署名（Apache-2.0）
  static const String attribution = 'BigMoeOnEdge · Helldez · Apache-2.0';

  /// 组装 bmoe-server 启动命令。
  ///
  /// [ggufPath] 为本机 GGUF 模型绝对路径；[allowLan] 为真时允许同网段设备
  /// （例如手机上的 MOTA）连接，此时必须设置密钥或显式 --no-api-key。
  static String buildCommand({
    required String ggufPath,
    required BmoeOffloadMode mode,
    int contextSize = defaultContext,
    int port = defaultPort,
    bool allowLan = false,
    String apiKey = '',
  }) {
    final path = ggufPath.trim().isEmpty ? '<模型.gguf 路径>' : ggufPath.trim();
    final isPlaceholder = path.startsWith('<') && path.endsWith('>');
    final modelArg = !isPlaceholder && path.contains(' ') && !path.startsWith('"')
        ? '"$path"'
        : path;
    final args = <String>[
      'bmoe-server',
      '-m',
      modelArg,
      '-c',
      '$contextSize',
      '--port',
      '$port',
      ...mode.cliFlags,
    ];
    if (allowLan) {
      args.add('--host 0.0.0.0');
      if (apiKey.trim().isNotEmpty) {
        // 不在命令里回显真实密钥，提示用户自行替换
        args.addAll(<String>['--api-key', '<你设置的密钥>']);
      } else {
        args.add('--no-api-key');
      }
    }
    return args.join(' ');
  }

  /// 由主机与端口推导 OpenAI 兼容 Base URL（ApiChatClient 会再补 /chat/completions）。
  static String baseUrlFor(String host, int port) {
    var h = host.trim();
    if (h.isEmpty) h = '127.0.0.1';
    if (!h.startsWith('http')) h = 'http://$h';
    final uri = Uri.tryParse(h);
    if (uri == null || uri.host.isEmpty) return 'http://127.0.0.1:$port/v1';
    return '${uri.scheme}://${uri.host}:$port/v1';
  }

  /// 健康检查地址：BMOE 的 /health 无需 API Key。
  static String healthUrl(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return '';
    // 用 null 清空 query/fragment，避免残留空的 ? 与 # 后缀
    return uri
        .replace(path: '/health', query: null, fragment: null)
        .toString();
  }

  /// 探测 BMOE 服务是否可达，并尽力读取当前加载的模型名。
  static Future<BmoeProbeResult> probe(
    String baseUrl, {
    String apiKey = '',
  }) async {
    final health = healthUrl(baseUrl);
    if (health.isEmpty) {
      return const BmoeProbeResult(reachable: false, message: 'API 地址不合法');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client
          .getUrl(Uri.parse(health))
          .timeout(const Duration(seconds: 5));
      final resp = await req.close().timeout(const Duration(seconds: 5));
      await resp.drain<void>();
      if (resp.statusCode != 200 && resp.statusCode != 204) {
        return BmoeProbeResult(
          reachable: false,
          statusCode: resp.statusCode,
          message: '服务返回 HTTP ${resp.statusCode}',
        );
      }

      // 尽力读取已加载模型（失败不影响可达性结论）
      String? modelId;
      try {
        final modelsUri = Uri.parse(
          baseUrl.replaceFirst(RegExp(r'/v1.*$'), '/v1/models'),
        );
        final modelReq = await client
            .getUrl(modelsUri)
            .timeout(const Duration(seconds: 5));
        if (apiKey.isNotEmpty) {
          modelReq.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
        }
        final modelResp = await modelReq.close().timeout(const Duration(seconds: 5));
        final body = await utf8.decoder.bind(modelResp).join();
        final data = jsonDecode(body);
        final list = data is Map ? data['data'] : null;
        if (list is List && list.isNotEmpty) {
          final first = list.first;
          if (first is Map && first['id'] is String) {
            final id = first['id'] as String;
            if (id.isNotEmpty) modelId = id;
          }
        }
      } catch (_) {
        // 忽略：/v1/models 需要 key 或服务尚未加载模型
      }

      return BmoeProbeResult(
        reachable: true,
        statusCode: resp.statusCode,
        message: modelId == null ? '连接成功（尚未加载模型）' : '连接成功',
        modelId: modelId,
      );
    } on TimeoutException {
      return const BmoeProbeResult(reachable: false, message: '连接超时（5s）');
    } catch (e) {
      return BmoeProbeResult(reachable: false, message: '连接失败：$e');
    } finally {
      client.close(force: true);
    }
  }
}
