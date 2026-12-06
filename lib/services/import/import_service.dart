import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

import '../../data/models/chat_turn.dart';
import '../chat_history_db.dart';
import '../dsh/dsh_plugin_service.dart';
import 'chat_export_parser.dart';

/// 一次导入的统计结果
class ImportSummary {
  ImportSummary({
    this.conversations = 0,
    this.turns = 0,
    this.plugins = 0,
    List<String>? warnings,
  }) : warnings = warnings ?? <String>[];

  int conversations;
  int turns;
  int plugins;
  final List<String> warnings;

  bool get isEmpty => conversations == 0 && plugins == 0;

  String get describe {
    final parts = <String>[];
    if (plugins > 0) parts.add('$plugins 个插件');
    if (conversations > 0) parts.add('$conversations 段对话（$turns 轮）');
    return parts.isEmpty ? '没有可导入的内容' : '已导入 ${parts.join('、')}';
  }
}

/// 一键导入服务。
///
/// 自动识别：
/// - DeepSeek / DSH / ChatGPT 对话导出（JSON / JSONL / Markdown / HTML / ZIP）
/// - DSH 插件包（ZIP / 本地目录）
///
/// 对话写入本地历史库，`modelId` 以 `import:` 前缀标记，便于历史页区分
/// 并进入只读查看页；插件交给 [DshPluginService] 安装。
class ImportService {
  ImportService._();

  static const String importedIdPrefix = 'import:';

  /// 统一入口：按路径类型（zip / 目录 / 文件）自动识别导入
  static Future<ImportSummary> importPath(String path, {String? fileName}) async {
    final summary = ImportSummary();
    final lower = path.toLowerCase();

    if (lower.endsWith('.zip')) {
      return _importZip(path, summary);
    }
    final dir = Directory(path);
    if (dir.existsSync()) {
      return _importDirectory(dir, summary);
    }
    final file = File(path);
    if (!file.existsSync()) {
      summary.warnings.add('文件不存在');
      return summary;
    }
    final content = _readText(file);
    if (content == null || content.trim().isEmpty) {
      summary.warnings.add('文件内容为空或不是文本');
      return summary;
    }
    final conversations = ChatExportParser.parse(
      content,
      filename: fileName ?? path,
    );
    if (conversations.isEmpty) {
      summary.warnings.add('未识别出对话内容（支持 DeepSeek / DSH / ChatGPT 导出）');
      return summary;
    }
    await _saveConversations(conversations, summary);
    return summary;
  }

  /// 批量导入目录下的所有可识别文件（跳过隐藏文件与依赖目录）
  static Future<ImportSummary> _importDirectory(
    Directory dir,
    ImportSummary summary,
  ) async {
    if (_isDshPluginDir(dir)) {
      await _installPluginFromDir(dir, summary);
      return summary;
    }
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => _isChatFile(f.path))
        .where((f) => !_isIgnoredPath(f.path))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) {
      summary.warnings.add('目录中没有可识别的对话文件');
      return summary;
    }
    for (final file in files) {
      final content = _readText(file);
      if (content == null || content.trim().isEmpty) continue;
      final conversations = ChatExportParser.parse(
        content,
        filename: file.path,
      );
      await _saveConversations(conversations, summary);
    }
    return summary;
  }

  static Future<ImportSummary> _importZip(
    String zipPath,
    ImportSummary summary,
  ) async {
    List<int> bytes;
    try {
      bytes = File(zipPath).readAsBytesSync();
    } catch (e) {
      summary.warnings.add('读取 ZIP 失败：$e');
      return summary;
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      summary.warnings.add('ZIP 格式无效：$e');
      return summary;
    }

    // 先判断是否为 DSH 插件包：任一 package.json 含 dsh 声明
    final isPlugin = archive.files.any((f) {
      if (!f.isFile || !f.name.endsWith('package.json')) return false;
      final text = _archiveText(f);
      return text != null && text.contains('"dsh"');
    });
    if (isPlugin) {
      await _installPluginFromZip(zipPath, summary);
      return summary;
    }

    // 作为对话归档：遍历文本文件解析
    final entries = archive.files
        .where((f) => f.isFile && _isChatFile(f.name))
        .where((f) => !_isIgnoredPath(f.name))
        .toList();
    if (entries.isEmpty) {
      summary.warnings.add('ZIP 中没有可识别的对话文件或 DSH 插件');
      return summary;
    }
    for (final entry in entries) {
      final text = _archiveText(entry);
      if (text == null || text.trim().isEmpty) continue;
      final conversations = ChatExportParser.parse(text, filename: entry.name);
      await _saveConversations(conversations, summary);
    }
    return summary;
  }

  static Future<void> _installPluginFromZip(
    String zipPath,
    ImportSummary summary,
  ) async {
    try {
      final plugin =
          await DshPluginService.to.installFromZip(zipPath);
      summary.plugins++;
      if (plugin.tools.isEmpty) {
        summary.warnings.add('${plugin.packageName} 未注册任何工具');
      }
    } catch (e) {
      summary.warnings.add('插件安装失败：$e');
    }
  }

  static Future<void> _installPluginFromDir(
    Directory dir,
    ImportSummary summary,
  ) async {
    try {
      final plugin =
          await DshPluginService.to.installFromDirectory(dir.path);
      summary.plugins++;
      if (plugin.tools.isEmpty) {
        summary.warnings.add('${plugin.packageName} 未注册任何工具');
      }
    } catch (e) {
      summary.warnings.add('插件安装失败：$e');
    }
  }

  /// 写入历史库。同一对话 id 重复导入时先清空旧记录（幂等）。
  static Future<void> _saveConversations(
    List<ImportedConversation> conversations,
    ImportSummary summary,
  ) async {
    for (final conv in conversations) {
      final pairs = pairMessages(conv.messages);
      if (pairs.isEmpty) continue;
      final modelId =
          '$importedIdPrefix${conv.source}:${_sanitize(conv.id)}';
      try {
        await ChatHistoryDatabase.instance.deleteTurnsForModel(modelId);
        var offset = 0;
        for (final pair in pairs) {
          final time = (pair.time ?? DateTime.now())
              .add(Duration(milliseconds: offset++));
          await ChatHistoryDatabase.instance.insertTurn(ChatTurn(
            modelId: modelId,
            modelName: conv.title,
            createdAt: time,
            userContent: pair.user,
            assistantContent: pair.assistant,
          ));
          summary.turns++;
        }
        summary.conversations++;
      } catch (e) {
        summary.warnings.add('写入「${conv.title}」失败：$e');
      }
    }
  }

  /// 消息序列 → 轮次（user + assistant）。连续 assistant 合并到同一轮。
  static List<({String user, String assistant, DateTime? time})> pairMessages(
    List<ImportedMessage> messages,
  ) {
    final result = <({String user, String assistant, DateTime? time})>[];
    String? pendingUser;
    DateTime? pendingTime;
    final assistantBuffer = <String>[];

    void flush() {
      if (pendingUser == null) return;
      result.add((
        user: pendingUser!,
        assistant: assistantBuffer.join('\n').trim(),
        time: pendingTime,
      ));
      pendingUser = null;
      pendingTime = null;
      assistantBuffer.clear();
    }

    for (final message in messages) {
      switch (message.role) {
        case 'user':
          flush();
          pendingUser = message.content;
          pendingTime = message.time;
          break;
        case 'assistant':
          if (pendingUser == null) {
            // 没有对应提问的独立回答：保留为一条记录（提问侧留空）
            result.add((user: '', assistant: message.content, time: message.time));
          } else {
            assistantBuffer.add(message.content);
          }
          break;
        default:
          // system 消息不单独成轮
          break;
      }
    }
    flush();
    return result;
  }

  // ---------- 工具 ----------

  static bool _isChatFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.json') ||
        lower.endsWith('.jsonl') ||
        lower.endsWith('.ndjson') ||
        lower.endsWith('.md') ||
        lower.endsWith('.markdown') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.html') ||
        lower.endsWith('.htm');
  }

  static bool _isIgnoredPath(String path) {
    final segments = path.toLowerCase().split(RegExp(r'[/\\]'));
    for (final segment in segments) {
      if (segment == 'node_modules' ||
          segment == '.git' ||
          segment == 'dist' ||
          segment == 'build') {
        return true;
      }
      if (segment.startsWith('.') && segment != '.') return true;
    }
    return false;
  }

  static bool _isDshPluginDir(Directory dir) {
    final pkg = File('${dir.path}${Platform.pathSeparator}package.json');
    if (!pkg.existsSync()) return false;
    try {
      final text = pkg.readAsStringSync();
      return text.contains('"dsh"');
    } catch (_) {
      return false;
    }
  }

  static String? _readText(File file) {
    try {
      return utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static String? _archiveText(ArchiveFile file) {
    final content = file.content;
    try {
      return utf8.decode(content, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static String _sanitize(String id) =>
      id.replaceAll(RegExp(r'[^\w.-]'), '_');
}
