import 'dart:convert';
import 'dart:io';

import 'dsh_models.dart';

/// DSH 插件清单解析。
///
/// 兼容范围（相较早期 MVP 大幅扩展）：
/// - `package.json`：`name` / `version` / `main` / `exports` / `dsh.bundle.patch`
/// - `dsh.bundle.patch` 支持字符串、字符串数组、`{path|file: ...}` 对象
/// - 补丁层文件支持 `cordis.patch.yml` / `cordis.yml` / `dsh.patch.yml` 等变体
/// - 补丁内容支持多 `insert` 条目、flow 样式 `- { id, name }`、`- insert:` 包装
/// - 入口解析支持相对路径、包自身裸说明符、`exports` 字段与 `.js/.mjs/.cjs`
///
/// 不引入完整 YAML 依赖，只解析本场景需要的键值结构。
class DshManifestParser {
  DshManifestParser._();

  /// 未显式声明时依次尝试的补丁文件名
  static const List<String> _defaultPatchNames = <String>[
    'cordis.patch.yml',
    'cordis.patch.yaml',
    'cordis.yml',
    'cordis.yaml',
    'dsh.patch.yml',
    'dsh.patch.yaml',
    'patch.yml',
    'patch.yaml',
  ];

  /// 解析插件目录，返回清单；缺文件或格式不符时抛 [DshPluginException]。
  static DshManifest parse(String pluginDir) {
    final dir = Directory(pluginDir);
    if (!dir.existsSync()) {
      throw const DshPluginException('插件目录不存在');
    }

    final pkgFile = File('${dir.path}${Platform.pathSeparator}package.json');
    if (!pkgFile.existsSync()) {
      throw const DshPluginException('未找到 package.json（不是有效的插件包）');
    }
    Map<String, dynamic> pkg;
    try {
      final decoded = jsonDecode(pkgFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) {
        throw const DshPluginException('package.json 格式错误');
      }
      pkg = decoded;
    } on DshPluginException {
      rethrow;
    } catch (_) {
      throw const DshPluginException('package.json 解析失败');
    }

    final packageName = pkg['name'] as String?;
    if (packageName == null || packageName.isEmpty) {
      throw const DshPluginException('package.json 缺少 name 字段');
    }

    // dsh.bundle.patch：缺失即视为非 DSH 插件包，明确拒绝
    // （与 DSH 官方行为一致：无该字段的包不会激活）
    final dshSection = (pkg['dsh'] as Map?)?.cast<String, dynamic>();
    final patchSpec = _patchSpecOf(dshSection);
    if (patchSpec == null) {
      throw const DshPluginException(
        'package.json 缺少 dsh.bundle.patch 声明（不是 DSH 插件包）',
      );
    }

    final patchFiles = _resolvePatchFiles(dir.path, patchSpec);
    if (patchFiles.isEmpty) {
      throw DshPluginException('补丁层文件不存在：${patchSpec.join(', ')}');
    }

    final inserts = <DshInsertEntry>[];
    for (final file in patchFiles) {
      inserts.addAll(_parsePatch(file.readAsStringSync(), packageName));
    }
    if (inserts.isEmpty) {
      throw const DshPluginException(
        '补丁层中未找到有效的 insert 条目（需要 id + name）',
      );
    }

    final exportsJson = pkg['exports'];
    final main = pkg['main'] as String?;
    final seen = <String>{};
    final resolved = <DshInsertEntry>[];
    for (final entry in inserts) {
      final entryFile = _resolveEntry(
        dir.path,
        entry.name,
        main,
        exportsJson,
        packageName,
      );
      // 同一入口文件只保留一条（多条 insert 指向同一模块时无需重复加载）
      final key = '${entry.id}|$entryFile';
      if (!seen.add(key)) continue;
      resolved.add(DshInsertEntry(
        id: entry.id,
        name: entry.name,
        entryFile: entryFile,
      ));
    }

    final primary = resolved.first;
    return DshManifest(
      packageName: packageName,
      version: pkg['version'] as String? ?? '0.0.0',
      inserts: resolved,
      pluginId: primary.id,
      entryFile: primary.entryFile,
      entryModule: primary.name,
    );
  }

  /// 从 dsh 段提取补丁文件声明，兼容多种形态：
  /// - `dsh.bundle.patch: './cordis.patch.yml'`
  /// - `dsh.bundle.patch: ['./a.yml', './b.yml']`
  /// - `dsh.bundle.patch: { path: './a.yml' }`
  /// - `dsh.patch: ...`（部分插件省略 bundle 层）
  static List<String>? _patchSpecOf(Map<String, dynamic>? dsh) {
    if (dsh == null) return null;
    Object? raw = (dsh['bundle'] as Map?)?['patch'];
    raw ??= dsh['patch'];
    if (raw == null) return null;
    final result = <String>[];
    if (raw is String) {
      if (raw.trim().isNotEmpty) result.add(raw.trim());
    } else if (raw is List) {
      for (final item in raw) {
        if (item is String && item.trim().isNotEmpty) result.add(item.trim());
      }
    } else if (raw is Map) {
      for (final key in const ['path', 'file', 'src', 'from']) {
        final v = raw[key];
        if (v is String && v.trim().isNotEmpty) result.add(v.trim());
      }
    }
    return result.isEmpty ? null : result;
  }

  /// 将声明路径（可能相对插件根目录）解析为实际存在的文件。
  /// 声明路径缺失时回退到约定文件名。
  static List<File> _resolvePatchFiles(String pluginDir, List<String> specs) {
    final sep = Platform.pathSeparator;
    final files = <File>[];
    final seen = <String>{};
    void addIfExists(String rel) {
      final normalized = _normalize(rel);
      final file = File('$pluginDir$sep$normalized');
      if (file.existsSync() && seen.add(file.absolute.path)) files.add(file);
    }

    for (final spec in specs) {
      addIfExists(spec);
    }
    if (files.isEmpty) {
      for (final name in _defaultPatchNames) {
        addIfExists(name);
      }
    }
    return files;
  }

  /// 解析补丁 YAML，返回全部 insert 条目。
  ///
  /// 兼容的形态：
  /// ```yaml
  /// insert:
  ///   - id: hello
  ///     name: './index.js'
  ///   - id: world
  ///     name: './world.js'
  ///   - { id: flow, name: './flow.js' }
  ///   - insert: id: wrapped
  ///     name: './wrapped.js'
  /// ```
  static List<DshInsertEntry> _parsePatch(String content, String fallbackId) {
    final entries = <DshInsertEntry>[];
    Map<String, String>? current;
    var inInsert = false;

    void flush() {
      final cur = current;
      current = null;
      if (cur == null) return;
      final id = cur['id']?.trim();
      final name = cur['name']?.trim();
      if (name == null || name.isEmpty) return;
      entries.add(DshInsertEntry(
        id: (id == null || id.isEmpty) ? fallbackId : id,
        name: name,
      ));
    }

    for (final rawLine in content.split('\n')) {
      final line = _stripComment(rawLine).trimRight();
      if (line.trim().isEmpty) continue;
      final trimmed = line.trim();

      if (RegExp(r'^insert\s*:').hasMatch(trimmed)) {
        inInsert = true;
        continue;
      }
      if (!inInsert) continue;

      // 顶层出现其他键：退出 insert 区
      if (!line.startsWith(' ') &&
          !line.startsWith('\t') &&
          !trimmed.startsWith('-')) {
        flush();
        inInsert = false;
        continue;
      }

      if (trimmed.startsWith('-')) {
        flush();
        current = <String, String>{};
        var rest = trimmed.substring(1).trim();
        if (rest.startsWith('insert:')) {
          rest = rest.substring(7).trim();
        }
        if (rest.startsWith('{')) {
          current!.addAll(_parseFlowMap(rest));
          flush();
          continue;
        }
        if (rest.isNotEmpty) _parseKeyValue(rest, current!);
        continue;
      }

      if (current != null) {
        _parseKeyValue(trimmed, current!);
      }
    }
    flush();
    return entries;
  }

  /// 解析 `- { id: a, name: './a.js' }` 这种 flow 映射
  static Map<String, String> _parseFlowMap(String raw) {
    final map = <String, String>{};
    var body = raw.trim();
    if (body.startsWith('{')) body = body.substring(1);
    if (body.endsWith('}')) body = body.substring(0, body.length - 1);
    final buffer = StringBuffer();
    var quote = '';
    final parts = <String>[];
    for (var i = 0; i < body.length; i++) {
      final c = body[i];
      if (quote.isNotEmpty) {
        buffer.write(c);
        if (c == quote && (i == 0 || body[i - 1] != r'\')) quote = '';
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
        buffer.write(c);
        continue;
      }
      if (c == ',') {
        parts.add(buffer.toString());
        buffer.clear();
        continue;
      }
      buffer.write(c);
    }
    if (buffer.isNotEmpty) parts.add(buffer.toString());
    for (final part in parts) {
      _parseKeyValue(part.trim(), map);
    }
    return map;
  }

  static void _parseKeyValue(String line, Map<String, String> out) {
    final match = RegExp(r'^([A-Za-z_][\w-]*)\s*:\s*(.*)$').firstMatch(line.trim());
    if (match == null) return;
    final key = match.group(1)!;
    if (key != 'id' && key != 'name') return;
    final value = _stripQuotes(match.group(2)!.trim());
    if (value.isEmpty) return;
    out[key] = value;
  }

  /// 去掉行尾注释（引号内的 `#` 不视为注释）
  static String _stripComment(String line) {
    var quote = '';
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (quote.isNotEmpty) {
        if (c == quote && (i == 0 || line[i - 1] != r'\')) quote = '';
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
        continue;
      }
      if (c == '#') return line.substring(0, i);
    }
    return line;
  }

  static String _stripQuotes(String s) {
    final t = s.trim();
    if (t.length >= 2 &&
        ((t.startsWith("'") && t.endsWith("'")) ||
            (t.startsWith('"') && t.endsWith('"')))) {
      return t.substring(1, t.length - 1);
    }
    return t;
  }

  /// 解析入口模块：
  /// - 相对路径相对插件目录
  /// - 裸说明符优先 `exports` 字段，其次 `main`，最后 `index.js/.mjs/.cjs`
  static String _resolveEntry(
    String pluginDir,
    String module,
    String? main,
    Object? exportsJson,
    String packageName,
  ) {
    final sep = Platform.pathSeparator;
    if (module.startsWith('./') ||
        module.startsWith('../') ||
        module.startsWith('/')) {
      var path = module.startsWith('/')
          ? '$pluginDir$module'
          : '$pluginDir$sep${_normalize(module)}';
      path = _completeJsPath(path);
      if (!File(path).existsSync()) {
        throw DshPluginException('入口文件不存在：$module');
      }
      if (path.endsWith('.ts') || path.endsWith('.tsx')) {
        throw DshPluginException('暂不支持 TypeScript 源码入口：$module（请使用编译后的 .js）');
      }
      return path;
    }

    // 裸说明符：优先包自身的 exports / main，其次 index 系列
    final candidates = <String>[];
    final exportTarget = _exportsEntry(exportsJson);
    if (exportTarget != null) candidates.add(exportTarget);
    if (main != null && main.isNotEmpty) candidates.add(main);
    // 说明符若就是包名，等价于包自身入口；其他子路径按相对路径尝试
    if (module != packageName && module.contains('/')) {
      candidates.add(module);
    }
    candidates.addAll(const <String>['index.js', 'index.mjs', 'index.cjs']);

    for (final candidate in candidates) {
      var path = '$pluginDir$sep${_normalize(candidate)}';
      path = _completeJsPath(path);
      if (File(path).existsSync() &&
          !path.endsWith('.ts') &&
          !path.endsWith('.tsx')) {
        return path;
      }
    }
    throw DshPluginException(
      '无法解析入口模块：$module（已尝试 exports / main / index.js）',
    );
  }

  /// 从 package.json exports 字段提取入口（支持字符串与条件对象）
  static String? _exportsEntry(Object? exportsJson) {
    if (exportsJson is String) return exportsJson;
    if (exportsJson is Map) {
      final root = exportsJson['.'] ?? exportsJson;
      if (root is String) return root;
      if (root is Map) {
        for (final key in const ['import', 'default', 'node', 'require']) {
          final v = root[key];
          if (v is String) return v;
        }
      }
    }
    return null;
  }

  /// 无扩展名时依次补 .js / .mjs / .cjs / /index.js
  static String _completeJsPath(String path) {
    if (File(path).existsSync()) return path;
    if (path.endsWith('.js') ||
        path.endsWith('.mjs') ||
        path.endsWith('.cjs') ||
        path.endsWith('.ts') ||
        path.endsWith('.tsx')) {
      return path;
    }
    for (final ext in const ['.js', '.mjs', '.cjs']) {
      if (File('$path$ext').existsSync()) return '$path$ext';
    }
    for (final name in const ['index.js', 'index.mjs', 'index.cjs']) {
      final candidate = '$path${Platform.pathSeparator}$name';
      if (File(candidate).existsSync()) return candidate;
    }
    return path;
  }

  static String _normalize(String p) => p.replaceAll('/', Platform.pathSeparator);
}

/// 一条 insert 条目（插件包可声明多个）
class DshInsertEntry {
  const DshInsertEntry({
    required this.id,
    required this.name,
    this.entryFile = '',
  });

  final String id;
  final String name;

  /// 解析后的入口文件绝对路径（_parsePatch 阶段为空）
  final String entryFile;
}

/// 解析结果
class DshManifest {
  const DshManifest({
    required this.packageName,
    required this.version,
    required this.pluginId,
    required this.entryFile,
    required this.entryModule,
    this.inserts = const <DshInsertEntry>[],
  });

  final String packageName;
  final String version;
  final String pluginId;
  final String entryFile;
  final String entryModule;

  /// 全部 insert 条目（含主条目）
  final List<DshInsertEntry> inserts;

  /// 去重后的入口文件列表
  List<String> get entryFiles => <String>{
        entryFile,
        ...inserts.map((e) => e.entryFile).where((p) => p.isNotEmpty),
      }.toList();
}
