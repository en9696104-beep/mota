import 'dart:convert';

/// 导入的一条消息
class ImportedMessage {
  const ImportedMessage({
    required this.role,
    required this.content,
    this.time,
  });

  /// user / assistant / system
  final String role;
  final String content;
  final DateTime? time;
}

/// 导入的一段会话
class ImportedConversation {
  const ImportedConversation({
    required this.id,
    required this.title,
    required this.messages,
    this.source = 'deepseek',
  });

  final String id;
  final String title;
  final List<ImportedMessage> messages;

  /// 来源标记：deepseek / dsh / chatgpt / markdown / html
  final String source;
}

/// 对话导出格式解析器。
///
/// 兼容：
/// - DeepSeek / DSH 风格 JSON：`[{id,title,messages:[{role,content}]}]`
/// - ChatGPT 导出 JSON：`[{title, mapping:{...}}]`
/// - JSONL / NDJSON：每行一条消息或一个会话
/// - Markdown：`## 用户` / `## 助手` / `**User**` 等角色标题
/// - HTML：去标签后按角色标记解析
class ChatExportParser {
  ChatExportParser._();

  /// 按文件名推断格式并解析；无法识别时返回空列表。
  static List<ImportedConversation> parse(String content, {String? filename}) {
    final lower = (filename ?? '').toLowerCase();
    if (lower.endsWith('.jsonl') || lower.endsWith('.ndjson')) {
      return parseJsonl(content);
    }
    if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
      return parseMarkdown(content);
    }
    if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      return parseHtml(content);
    }

    // 未知扩展名：依次尝试 JSON → JSONL → Markdown → HTML
    final decoded = tryDecodeJson(content);
    if (decoded != null) {
      final list = fromJson(decoded);
      if (list.isNotEmpty) return list;
    }
    final jsonl = parseJsonl(content);
    if (jsonl.isNotEmpty) return jsonl;
    final md = parseMarkdown(content);
    if (md.isNotEmpty) return md;
    return parseHtml(content);
  }

  static Object? tryDecodeJson(String content) {
    final text = content.trim();
    if (text.isEmpty) return null;
    if (!text.startsWith('{') && !text.startsWith('[')) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  /// 解析已解码的 JSON 结构
  static List<ImportedConversation> fromJson(Object? decoded) {
    if (decoded is List) {
      // 情况 A：会话数组
      final conversations = <ImportedConversation>[];
      for (var i = 0; i < decoded.length; i++) {
        final item = decoded[i];
        final conv = _conversationOf(item, index: i);
        if (conv != null) conversations.add(conv);
      }
      if (conversations.isNotEmpty) return conversations;
      // 情况 B：消息数组（单会话）
      final messages = _messagesOf(decoded);
      if (messages.isNotEmpty) {
        return <ImportedConversation>[
          ImportedConversation(
            id: 'json-${_stableHash(decoded.toString())}',
            title: '导入的对话',
            messages: messages,
          ),
        ];
      }
      return const <ImportedConversation>[];
    }
    if (decoded is Map) {
      // 容器形态：conversations / data / chats / sessions
      for (final key in const ['conversations', 'data', 'chats', 'sessions']) {
        final nested = decoded[key];
        if (nested is List) {
          final list = fromJson(nested);
          if (list.isNotEmpty) return list;
        }
      }
      final single = _conversationOf(decoded, index: 0);
      if (single != null) return <ImportedConversation>[single];
      // 单条消息
      final messages = _messagesOf(<Object?>[decoded]);
      if (messages.isNotEmpty) {
        return <ImportedConversation>[
          ImportedConversation(
            id: 'json-${_stableHash(decoded.toString())}',
            title: '导入的对话',
            messages: messages,
          ),
        ];
      }
    }
    return const <ImportedConversation>[];
  }

  /// 解析 JSONL：逐行解析，混合支持「消息行」与「会话行」
  static List<ImportedConversation> parseJsonl(String content) {
    final conversations = <ImportedConversation>[];
    final pending = <ImportedMessage>[];
    String? pendingTitle;

    void flushPending() {
      if (pending.isEmpty) return;
      conversations.add(ImportedConversation(
        id: 'jsonl-${_stableHash(pending.map((m) => m.content).join('|'))}',
        title: pendingTitle ?? '导入的对话',
        messages: List<ImportedMessage>.from(pending),
        source: 'dsh',
      ));
      pending.clear();
      pendingTitle = null;
    }

    for (final line in const LineSplitter().convert(content)) {
      final text = line.trim();
      if (text.isEmpty) continue;
      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } catch (_) {
        continue;
      }
      if (decoded is Map) {
        if (decoded['messages'] is List || decoded['mapping'] is Map) {
          flushPending();
          final conv = _conversationOf(decoded, index: conversations.length);
          if (conv != null) conversations.add(conv);
          continue;
        }
        final role = _roleOf(decoded['role'] ?? decoded['sender']);
        final body = _contentText(decoded['content'] ?? decoded['text'] ?? decoded['message']);
        if (role != null && body.isNotEmpty) {
          pendingTitle ??= decoded['title'] as String?;
          pending.add(ImportedMessage(
            role: role,
            content: body,
            time: _timeOf(decoded),
          ));
        }
      }
    }
    flushPending();
    return conversations;
  }

  /// 解析 Markdown 导出
  static List<ImportedConversation> parseMarkdown(String content) {
    final messages = <ImportedMessage>[];
    final buffer = StringBuffer();
    String? role;
    String? title;

    void flush() {
      final text = buffer.toString().trim();
      buffer.clear();
      if (role != null && text.isNotEmpty) {
        messages.add(ImportedMessage(role: role, content: text));
      }
    }

    for (final line in const LineSplitter().convert(content)) {
      final trimmed = line.trim();
      if (title == null && RegExp(r'^#\s+').hasMatch(trimmed)) {
        title = trimmed.replaceFirst(RegExp(r'^#+\s*'), '').trim();
        continue;
      }
      final matched = _markdownRoleOf(trimmed);
      if (matched != null) {
        flush();
        role = matched;
        continue;
      }
      if (role != null) buffer.writeln(line);
    }
    flush();

    if (messages.isEmpty) return const <ImportedConversation>[];
    return <ImportedConversation>[
      ImportedConversation(
        id: 'md-${_stableHash(content)}',
        title: title ?? '导入的对话',
        messages: messages,
        source: 'markdown',
      ),
    ];
  }

  /// 解析 HTML 导出：去脚本/样式与标签后按角色标记解析
  static List<ImportedConversation> parseHtml(String content) {
    var text = content
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        // 块级标签（开/闭）都转成换行，避免「用户你好」粘连
        .replaceAll(
          RegExp(
            r'</?(p|div|li|h[1-6]|tr|td|section|article|header|footer|blockquote|pre)\b[^>]*>',
            caseSensitive: false,
          ),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), '');
    text = _decodeEntities(text);
    final conversations = parseMarkdown(text);
    if (conversations.isEmpty) return const <ImportedConversation>[];
    return conversations
        .map((c) => ImportedConversation(
              id: c.id,
              title: c.title,
              messages: c.messages,
              source: 'html',
            ))
        .toList();
  }

  // ---------- 内部 ----------

  static ImportedConversation? _conversationOf(Object? raw, {int index = 0}) {
    if (raw is! Map) return null;

    // ChatGPT 导出：mapping 树
    final mapping = raw['mapping'];
    if (mapping is Map) {
      final messages = _messagesFromChatGptMapping(mapping);
      if (messages.isNotEmpty) {
        return ImportedConversation(
          id: _idOf(raw) ?? 'chatgpt-$index',
          title: _titleOf(raw) ?? 'ChatGPT 对话',
          messages: messages,
          source: 'chatgpt',
        );
      }
    }

    final rawMessages = raw['messages'] ?? raw['turns'] ?? raw['history'];
    if (rawMessages is! List) return null;
    final messages = _messagesOf(rawMessages, fallbackTime: _timeOf(raw));
    if (messages.isEmpty) return null;
    return ImportedConversation(
      id: _idOf(raw) ?? 'conv-$index',
      title: _titleOf(raw) ?? '导入的对话',
      messages: messages,
    );
  }

  static List<ImportedMessage> _messagesOf(
    Object? raw, {
    DateTime? fallbackTime,
  }) {
    if (raw is! List) return const <ImportedMessage>[];
    final out = <ImportedMessage>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final role = _roleOf(item['role'] ?? item['sender'] ?? item['author']);
      final content = _contentText(
        item['content'] ?? item['text'] ?? item['message'] ?? item['answer'],
      );
      if (role == null || content.isEmpty) continue;
      out.add(ImportedMessage(
        role: role,
        content: content,
        time: _timeOf(item) ?? fallbackTime,
      ));
    }
    return out;
  }

  static List<ImportedMessage> _messagesFromChatGptMapping(Map mapping) {
    final nodes = <Map>[];
    for (final value in mapping.values) {
      if (value is Map) nodes.add(value);
    }
    nodes.sort((a, b) {
      final ma = a['message'];
      final mb = b['message'];
      final ta = ma is Map ? _epochOf(ma['create_time']) : 0;
      final tb = mb is Map ? _epochOf(mb['create_time']) : 0;
      return ta.compareTo(tb);
    });
    final out = <ImportedMessage>[];
    for (final node in nodes) {
      final message = node['message'];
      if (message is! Map) continue;
      final author = message['author'];
      final role = _roleOf(author is Map ? author['role'] : null);
      final content = message['content'];
      String body = '';
      if (content is Map) {
        final parts = content['parts'];
        if (parts is List) {
          body = parts
              .map((p) => p is String ? p : _contentText(p))
              .where((p) => p.isNotEmpty)
              .join('\n');
        } else {
          body = _contentText(content['text']);
        }
      } else {
        body = _contentText(content);
      }
      if (role == null || body.trim().isEmpty) continue;
      out.add(ImportedMessage(
        role: role,
        content: body.trim(),
        time: _timeOf(message),
      ));
    }
    return out;
  }

  static String? _idOf(Map raw) {
    for (final key in const ['id', 'conversation_id', 'session_id', 'uuid']) {
      final v = raw[key];
      if (v is String && v.isNotEmpty) return v;
      if (v is num) return v.toString();
    }
    return null;
  }

  static String? _titleOf(Map raw) {
    for (final key in const ['title', 'name', 'subject', 'topic']) {
      final v = raw[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  static String? _roleOf(Object? raw) {
    final r = (raw?.toString() ?? '').toLowerCase().trim();
    if (r.isEmpty) return null;
    if (r.contains('system') || r == '系统') return 'system';
    if (r.contains('user') ||
        r == 'human' ||
        r == 'you' ||
        r == '客户' ||
        r == '用户') {
      return 'user';
    }
    if (r.contains('assistant') ||
        r == 'ai' ||
        r == 'bot' ||
        r == 'model' ||
        r == 'gpt' ||
        r == 'deepseek' ||
        r == '助手') {
      return 'assistant';
    }
    return null;
  }

  /// 内容可能是字符串、数组（多段）或对象
  static String _contentText(Object? raw) {
    if (raw == null) return '';
    if (raw is String) return raw.trim();
    if (raw is num || raw is bool) return raw.toString();
    if (raw is List) {
      return raw
          .map((item) {
            if (item is String) return item;
            if (item is Map) {
              return _contentText(item['text'] ?? item['content']);
            }
            return '';
          })
          .where((s) => s.isNotEmpty)
          .join('\n')
          .trim();
    }
    if (raw is Map) {
      final direct = raw['text'] ?? raw['content'] ?? raw['value'];
      if (direct != null) return _contentText(direct);
    }
    return '';
  }

  static DateTime? _timeOf(Map raw) {
    for (final key in const [
      'created_at',
      'create_time',
      'timestamp',
      'time',
      'updated_at',
      'date',
    ]) {
      final parsed = _parseTime(raw[key]);
      if (parsed != null) return parsed;
    }
    return null;
  }

  static int _epochOf(Object? raw) => _parseTime(raw)?.millisecondsSinceEpoch ?? 0;

  static DateTime? _parseTime(Object? raw) {
    if (raw == null) return null;
    if (raw is num) {
      final n = raw.toInt();
      // 秒 / 毫秒自适应
      if (n > 1000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(n);
      }
      if (n > 1000000000) {
        return DateTime.fromMillisecondsSinceEpoch(n * 1000);
      }
      return null;
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      final asInt = int.tryParse(trimmed);
      if (asInt != null) return _parseTime(asInt);
      return DateTime.tryParse(trimmed);
    }
    return null;
  }

  static String? _markdownRoleOf(String line) {
    final normalized = line
        .replaceAll(RegExp(r'^#{1,6}\s*'), '')
        .replaceAll(RegExp(r'^\*\*|\*\*$'), '')
        .replaceAll(RegExp(r'^__|__$'), '')
        .replaceAll(RegExp(r'[:：]\s*$'), '')
        .trim();
    if (normalized.length > 20) return null;
    switch (normalized.toLowerCase()) {
      case '用户':
      case 'user':
      case 'human':
      case 'you':
        return 'user';
      case '助手':
      case 'assistant':
      case 'ai':
      case 'deepseek':
      case 'bot':
        return 'assistant';
      case '系统':
      case 'system':
        return 'system';
    }
    return null;
  }

  static String _decodeEntities(String text) {
    return text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&amp;', '&');
  }

  static String _stableHash(String input) {
    var hash = 0;
    for (var i = 0; i < input.length; i++) {
      hash = (hash * 31 + input.codeUnitAt(i)) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }
}
