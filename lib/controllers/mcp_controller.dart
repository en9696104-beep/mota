import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/mcp/mcp_config_parser.dart';
import '../services/mcp/mcp_presets.dart';
import '../services/mcp/mcp_protocol.dart';

/// 一次配置导入的结果（给 UI 汇报用）
class McpImportSummary {
  const McpImportSummary({
    required this.added,
    required this.failed,
    this.warnings = const <String>[],
  });

  /// 成功连接并入库的服务器名
  final List<String> added;

  /// 连接失败的服务器名
  final List<String> failed;

  /// 解析阶段的跳过说明（stdio、缺 url 等）
  final List<String> warnings;

  String describe() {
    final parts = <String>[];
    if (added.isNotEmpty) parts.add('已连接 ${added.length} 个应用');
    if (failed.isNotEmpty) parts.add('${failed.length} 个连接失败');
    if (warnings.isNotEmpty) parts.add(warnings.first);
    return parts.isEmpty ? '未发现可用配置' : parts.join(' · ');
  }
}

/// 一个已配置的 MCP 服务器连接（含运行时状态）
class McpServerEntry {
  McpServerEntry({
    required this.url,
    this.name = '',
    this.headers = const <String, String>{},
  });

  /// Streamable HTTP 端点（如 http://192.168.1.5:3000/mcp）
  final String url;

  /// 展示名（应用名；为空时回退到主机名）
  final String name;

  /// 附加请求头（如 Authorization: Bearer xxx）
  final Map<String, String> headers;

  /// 连接是否就绪（initialize + tools/list 均成功）
  final connected = false.obs;

  /// 该服务器暴露的工具
  final tools = <McpTool>[].obs;

  /// 最近一次连接错误信息
  final error = ''.obs;

  /// 界面展示标题
  String get label {
    if (name.isNotEmpty) return name;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    return uri.host;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'url': url,
    if (name.isNotEmpty) 'name': name,
    if (headers.isNotEmpty) 'headers': headers,
  };

  /// 容忍脏数据：缺 url 返回 null
  static McpServerEntry? fromJson(Map<String, dynamic> json) {
    final url = json['url'];
    if (url is! String || url.trim().isEmpty) return null;
    final rawHeaders = json['headers'];
    return McpServerEntry(
      url: url.trim(),
      name: '${json['name'] ?? ''}'.trim(),
      headers: rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry('$k', '$v'))
          : const <String, String>{},
    );
  }
}

/// MCP 客户端：连接外部 MCP 服务器（Streamable HTTP），
/// 管理工具发现与调用，供本地模型的 function calling 使用
class McpController extends GetxController {
  final servers = <McpServerEntry>[].obs;

  static const String _prefsKey = 'mcp_servers_v2';
  static const String _legacyPrefsKey = 'mcp_servers_v1';
  static const Duration _rpcTimeout = Duration(seconds: 15);

  @override
  void onInit() {
    super.onInit();
    _loadFromPrefs();
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_prefsKey);
    final entries = <McpServerEntry>[];
    if (raw != null) {
      for (final item in raw) {
        try {
          final decoded = jsonDecode(item);
          if (decoded is Map) {
            final entry = McpServerEntry.fromJson(decoded.cast<String, dynamic>());
            if (entry != null) entries.add(entry);
          }
        } catch (_) {
          // 单条脏数据不影响其它条目
        }
      }
    }
    if (entries.isEmpty) {
      // 旧版本只存了 URL 列表，迁移过来
      final legacy = prefs.getStringList(_legacyPrefsKey) ?? const <String>[];
      entries.addAll(legacy.map((u) => McpServerEntry(url: u)));
    }
    servers.assignAll(entries);
    // 自动重连（静默；失败的标记为未连接，不阻塞 UI）
    for (final entry in servers.toList()) {
      _connect(entry);
    }
  }

  Future<void> _saveToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _prefsKey,
      servers.map((s) => jsonEncode(s.toJson())).toList(),
    );
  }

  /// 规范化 URL：补全 http:// 前缀
  static String normalizeUrl(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return url;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    // 去掉末尾斜杠，保持端点干净
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// 添加并连接一个 MCP 服务器；连接失败返回 false（条目保留以便重试/删除）
  Future<bool> addServer(
    String rawUrl, {
    String? name,
    Map<String, String> headers = const <String, String>{},
  }) async {
    final url = normalizeUrl(rawUrl);
    if (url.isEmpty) return false;
    if (servers.any((s) => s.url == url)) {
      Get.snackbar('已存在', '该服务器已在列表中');
      return false;
    }
    final entry = McpServerEntry(
      url: url,
      name: (name ?? '').trim(),
      headers: headers,
    );
    servers.add(entry);
    final ok = await _connect(entry);
    await _saveToPrefs();
    return ok;
  }

  /// 添加一个预设应用（如 DeepWiki / GitHub），必要时带上用户填的 Key
  Future<bool> addPreset(McpPreset preset, {String? input}) {
    return addServer(
      preset.resolveUrl(input),
      name: preset.name,
      headers: preset.resolveHeaders(input),
    );
  }

  /// 导入 `mcpServers` 配置（Claude Desktop / Cursor / VS Code 风格）
  Future<McpImportSummary> importConfig(String raw) async {
    final parsed = parseMcpServersConfig(raw);
    final added = <String>[];
    final failed = <String>[];
    for (final item in parsed.entries) {
      final url = normalizeUrl(item.url);
      if (servers.any((s) => s.url == url)) {
        continue;
      }
      final ok = await addServer(url, name: item.name, headers: item.headers);
      if (ok) {
        added.add(item.name);
      } else {
        failed.add(item.name);
      }
    }
    return McpImportSummary(
      added: added,
      failed: failed,
      warnings: parsed.warnings,
    );
  }

  /// 移除服务器（不断开底层连接，MCP 无状态）
  Future<void> removeServer(McpServerEntry entry) async {
    servers.remove(entry);
    await _saveToPrefs();
  }

  /// 重连（刷新工具列表）
  Future<bool> reconnect(McpServerEntry entry) => _connect(entry);

  Future<bool> _connect(McpServerEntry entry) async {
    entry.error.value = '';
    try {
      final initResponse = await _rpc(
        entry.url,
        McpMethod.initialize,
        headers: entry.headers,
        params: <String, dynamic>{
          'protocolVersion': mcpProtocolVersion,
          'capabilities': <String, dynamic>{},
          'clientInfo': <String, dynamic>{'name': 'MOTA', 'version': '1.0.0'},
        },
      );
      if (initResponse == null) {
        throw Exception('无响应');
      }
      if (initResponse['error'] is Map) {
        final err = initResponse['error'] as Map;
        throw Exception(err['message'] ?? 'initialize 失败');
      }
      final toolsResponse = await _rpc(
        entry.url,
        McpMethod.toolsList,
        headers: entry.headers,
      );
      final result = toolsResponse?['result'];
      final toolsJson = result is Map ? result['tools'] : null;
      entry.tools.assignAll(
        toolsJson is List
            ? toolsJson
                  .whereType<Map>()
                  .map((e) => McpTool.fromJson(e.cast<String, dynamic>()))
                  .whereType<McpTool>()
                  .toList()
            : <McpTool>[],
      );
      entry.connected.value = true;
      return true;
    } catch (e) {
      entry.connected.value = false;
      entry.tools.clear();
      entry.error.value = _friendlyError(e);
      return false;
    }
  }

  /// 调用某个服务器上的工具
  Future<McpToolResult> callTool(
    McpServerEntry entry,
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final response = await _rpc(
      entry.url,
      McpMethod.toolsCall,
      params: <String, dynamic>{'name': name, 'arguments': arguments},
      headers: entry.headers,
    );
    if (response == null) throw Exception('服务器无响应');
    if (response['error'] is Map) {
      final err = response['error'] as Map;
      throw Exception(err['message'] ?? '工具调用失败');
    }
    final result = response['result'];
    if (result is Map) {
      return McpToolResult.fromJson(result.cast<String, dynamic>());
    }
    throw Exception('返回格式不符');
  }

  /// 所有已连接服务器的工具（带来源服务器）
  List<({McpServerEntry server, McpTool tool})> get allTools {
    final list = <({McpServerEntry server, McpTool tool})>[];
    for (final server in servers) {
      if (!server.connected.value) continue;
      for (final tool in server.tools) {
        list.add((server: server, tool: tool));
      }
    }
    return list;
  }

  int get totalToolCount => allTools.length;

  /// 发送一条 JSON-RPC 请求；兼容纯 JSON 与 SSE（data: 前缀）两种响应
  Future<Map<String, dynamic>?> _rpc(
    String url,
    String method, {
    Map<String, dynamic>? params,
    Map<String, String> headers = const <String, String>{},
  }) async {
    final response = await Dio()
        .post<dynamic>(
          url,
          data: <String, dynamic>{
            'jsonrpc': '2.0',
            'id': DateTime.now().microsecondsSinceEpoch,
            'method': method,
            if (params != null) 'params': params,
          },
          options: Options(
            headers: <String, String>{
              'Accept': 'application/json, text/event-stream',
              ...headers,
            },
            responseType: ResponseType.plain,
          ),
        )
        .timeout(_rpcTimeout);
    return _decodeRpcBody(response.data);
  }

  /// 解析响应体：优先 JSON；SSE 格式（data: {json}）时提取最后一条
  static Map<String, dynamic>? _decodeRpcBody(dynamic data) {
    if (data is Map) return data.cast<String, dynamic>();
    if (data is! String || data.trim().isEmpty) return null;
    final text = data.trim();
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      // 非纯 JSON：按 SSE 行解析
    }
    Map<String, dynamic>? last;
    for (final line in const LineSplitter().convert(text)) {
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map) last = decoded.cast<String, dynamic>();
      } catch (_) {}
    }
    return last;
  }

  static String _friendlyError(Object e) {
    final text = e.toString();
    if (text.contains('TimeoutException') || text.contains('timed out')) {
      return '连接超时，请检查地址与网络';
    }
    if (text.contains('SocketException') || text.contains('Connection')) {
      return '无法连接，请检查地址是否可达';
    }
    return text.length > 80 ? '${text.substring(0, 80)}…' : text;
  }
}
