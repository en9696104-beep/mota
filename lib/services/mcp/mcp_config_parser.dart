import 'dart:convert';

/// 从 `mcpServers` 配置里解析出的一条服务器
class McpConfigEntry {
  const McpConfigEntry({
    required this.name,
    required this.url,
    this.headers = const <String, String>{},
  });

  final String name;
  final String url;
  final Map<String, String> headers;
}

/// 解析结果：成功的条目 + 跳过原因（如 stdio 本地进程）
class McpConfigParseResult {
  const McpConfigParseResult({
    required this.entries,
    this.warnings = const <String>[],
  });

  final List<McpConfigEntry> entries;

  /// 可读的跳过/异常说明（逐条给用户看）
  final List<String> warnings;

  bool get isEmpty => entries.isEmpty;
}

/// 解析 Claude Desktop / Cursor / VS Code 风格的外接配置：
///
/// ```json
/// { "mcpServers": { "deepwiki": { "url": "https://mcp.deepwiki.com/mcp" } } }
/// ```
///
/// 兼容：`servers` 键、直接以服务器名为键的对象、`url|serverUrl|endpoint|httpUrl`、
/// `headers` 自定义请求头、`type: http|streamable-http`；JSON 外层 Markdown 代码围栏会被剥掉。
/// stdio（`command`）类条目在手机端无法拉起子进程，记录 warning 后跳过。
McpConfigParseResult parseMcpServersConfig(String raw) {
  final entries = <McpConfigEntry>[];
  final warnings = <String>[];

  final text = _stripFence(raw);
  if (text.isEmpty) {
    return const McpConfigParseResult(
      entries: <McpConfigEntry>[],
      warnings: <String>['配置为空'],
    );
  }

  dynamic decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return const McpConfigParseResult(
      entries: <McpConfigEntry>[],
      warnings: <String>['不是合法的 JSON'],
    );
  }

  final servers = _serversMap(decoded);
  if (servers == null) {
    return const McpConfigParseResult(
      entries: <McpConfigEntry>[],
      warnings: <String>['未找到 mcpServers 配置'],
    );
  }

  servers.forEach((name, value) {
    if (value is! Map) {
      warnings.add('$name：配置格式不正确');
      return;
    }
    final config = value.cast<dynamic, dynamic>();
    final type = '${config['type'] ?? config['transport'] ?? ''}'.toLowerCase();
    final url = _firstString(config, const <String>[
      'url',
      'serverUrl',
      'endpoint',
      'httpUrl',
    ]);

    if (url == null || url.isEmpty) {
      if (config['command'] != null || type == 'stdio') {
        warnings.add('$name：本地命令（stdio）无法在手机上运行');
      } else {
        warnings.add('$name：缺少 url 字段');
      }
      return;
    }
    if (type == 'stdio') {
      warnings.add('$name：本地命令（stdio）无法在手机上运行');
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      warnings.add('$name：地址需以 http(s):// 开头');
      return;
    }

    entries.add(
      McpConfigEntry(
        name: name,
        url: url,
        headers: _headersOf(config['headers']),
      ),
    );
  });

  if (entries.isEmpty && warnings.isEmpty) {
    warnings.add('未找到可用的 HTTP 服务器');
  }
  return McpConfigParseResult(entries: entries, warnings: warnings);
}

/// 去掉 ```json ... ``` 围栏，兼容用户整段粘贴
String _stripFence(String raw) {
  var text = raw.trim();
  if (!text.startsWith('```')) return text;
  final firstLineEnd = text.indexOf('\n');
  if (firstLineEnd < 0) return '';
  text = text.substring(firstLineEnd + 1).trimRight();
  if (text.endsWith('```')) {
    text = text.substring(0, text.length - 3).trimRight();
  }
  return text;
}

/// 找到「服务器名 → 配置」的映射
Map<String, dynamic>? _serversMap(dynamic decoded) {
  if (decoded is! Map) return null;
  final map = decoded.cast<String, dynamic>();
  for (final key in const <String>['mcpServers', 'servers', 'mcp_servers']) {
    final value = map[key];
    if (value is Map) {
      return value.map((k, v) => MapEntry('$k', v));
    }
    // VS Code 的 servers 数组：name + url
    if (value is List) {
      final result = <String, dynamic>{};
      for (var i = 0; i < value.length; i++) {
        final item = value[i];
        if (item is Map) {
          final name = '${item['name'] ?? 'server${i + 1}'}';
          result[name] = item;
        }
      }
      if (result.isNotEmpty) return result;
    }
  }
  // 直接以服务器名为键：{ "deepwiki": { "url": ... } }
  final looksLikeServers = map.values.every((v) => v is Map);
  if (looksLikeServers && map.isNotEmpty) return map;
  return null;
}

String? _firstString(Map<dynamic, dynamic> config, List<String> keys) {
  for (final key in keys) {
    final value = config[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

Map<String, String> _headersOf(dynamic raw) {
  if (raw is! Map) return const <String, String>{};
  final headers = <String, String>{};
  raw.forEach((key, value) {
    if (value == null) return;
    headers['$key'] = '$value';
  });
  return headers;
}
