import 'package:flutter_test/flutter_test.dart';
import 'package:mota/services/import/chat_export_parser.dart';

/// 对话导出解析契约测试（DeepSeek / DSH / ChatGPT / Markdown / HTML）
void main() {
  group('DeepSeek JSON', () {
    test('会话数组：标题、消息、时间', () {
      const json = '''
[
  {
    "id": "conv-1",
    "title": "测试会话",
    "created_at": 1710000000,
    "messages": [
      {"role": "user", "content": "你好"},
      {"role": "assistant", "content": "你好，有什么可以帮你？"},
      {"role": "user", "content": "介绍一下你自己"}
    ]
  }
]
''';
      final convs = ChatExportParser.parse(json, filename: 'deepseek.json');
      expect(convs.length, 1);
      expect(convs.first.id, 'conv-1');
      expect(convs.first.title, '测试会话');
      expect(convs.first.messages.length, 3);
      expect(convs.first.messages.first.role, 'user');
      expect(convs.first.messages[1].role, 'assistant');
      expect(convs.first.messages.first.time?.year, 2024);
    });

    test('content 为多段数组时拼接文本', () {
      const json = '''
[{"id":"c2","title":"多段","messages":[
  {"role":"user","content":[{"type":"text","text":"第一段"},{"type":"text","text":"第二段"}]}
]}]
''';
      final convs = ChatExportParser.parse(json, filename: 'a.json');
      expect(convs.first.messages.first.content, contains('第一段'));
      expect(convs.first.messages.first.content, contains('第二段'));
    });

    test('单会话对象 + 容器字段 conversations', () {
      const json = '''
{"conversations":[
  {"id":"c3","title":"容器","messages":[{"role":"human","content":"hi"},{"role":"bot","content":"hello"}]}
]}
''';
      final convs = ChatExportParser.parse(json, filename: 'a.json');
      expect(convs.length, 1);
      expect(convs.first.messages.map((m) => m.role), containsAll(['user', 'assistant']));
    });

    test('顶层消息数组视为单会话', () {
      const json = '''
[{"role":"user","content":"hi"},{"role":"assistant","content":"hello"}]
''';
      final convs = ChatExportParser.parse(json, filename: 'a.json');
      expect(convs.length, 1);
      expect(convs.first.messages.length, 2);
    });
  });

  group('ChatGPT 导出', () {
    test('mapping 树按时间还原消息', () {
      const json = '''
[
  {
    "id": "cgpt-1",
    "title": "ChatGPT 会话",
    "mapping": {
      "a": {"message": {"author": {"role": "user"}, "content": {"parts": ["你好"]}, "create_time": 1710000000}},
      "b": {"message": {"author": {"role": "assistant"}, "content": {"parts": ["你好呀"]}, "create_time": 1710000005}}
    }
  }
]
''';
      final convs = ChatExportParser.parse(json, filename: 'conversations.json');
      expect(convs.length, 1);
      expect(convs.first.source, 'chatgpt');
      expect(convs.first.messages.length, 2);
      expect(convs.first.messages.first.role, 'user');
      expect(convs.first.messages.last.content, '你好呀');
    });
  });

  group('JSONL / NDJSON', () {
    test('逐行消息聚合成会话', () {
      const text = '''
{"role":"user","content":"第一句","time":1710000000}
{"role":"assistant","content":"第一答"}
{"role":"user","content":"第二句"}
{"role":"assistant","content":"第二答"}
''';
      final convs = ChatExportParser.parse(text, filename: 'dsh-export.jsonl');
      expect(convs.length, 1);
      expect(convs.first.source, 'dsh');
      expect(convs.first.messages.length, 4);
    });

    test('会话行与消息行混合', () {
      const text = '''
{"title":"A","messages":[{"role":"user","content":"a1"},{"role":"assistant","content":"a2"}]}
{"role":"user","content":"loose"}
''';
      final convs = ChatExportParser.parse(text, filename: 'x.jsonl');
      expect(convs.length, 2);
    });
  });

  group('Markdown 导出', () {
    test('角色标题切换 + 标题提取', () {
      const md = '''
# 我的标题

## 用户
你好

## 助手
你好，有什么可以帮你？

## 用户
讲个笑话
''';
      final convs = ChatExportParser.parse(md, filename: 'chat.md');
      expect(convs.length, 1);
      expect(convs.first.title, '我的标题');
      expect(convs.first.messages.length, 3);
      expect(convs.first.messages.first.content, '你好');
      expect(convs.first.messages[1].content, contains('有什么可以帮你'));
    });

    test('**User** / **Assistant** 加粗标题', () {
      const md = '''
**User**
hi
**Assistant**
hello
''';
      final convs = ChatExportParser.parse(md, filename: 'chat.md');
      expect(convs.first.messages.length, 2);
      expect(convs.first.messages.first.role, 'user');
    });
  });

  group('HTML 导出', () {
    test('去标签后按角色解析', () {
      const html = '''
<html><body>
<h1>网页标题</h1>
<div><strong>用户</strong><p>你好</p></div>
<div><strong>助手</strong><p>在的</p></div>
</body></html>
''';
      final convs = ChatExportParser.parse(html, filename: 'chat.html');
      expect(convs.length, 1);
      expect(convs.first.messages.length, 2);
      expect(convs.first.messages.first.content, '你好');
      expect(convs.first.messages.last.content, '在的');
    });

    test('HTML 实体解码', () {
      const html = '<div><strong>用户</strong><p>a &amp; b &lt;c&gt;</p></div>';
      final convs = ChatExportParser.parse(html, filename: 'x.html');
      expect(convs.first.messages.first.content, 'a & b <c>');
    });
  });

  group('健壮性', () {
    test('空内容 / 非对话文本返回空', () {
      expect(ChatExportParser.parse('', filename: 'a.json'), isEmpty);
      expect(ChatExportParser.parse('hello world', filename: 'a.txt'), isEmpty);
      expect(ChatExportParser.parse('{}', filename: 'a.json'), isEmpty);
    });

    test('未知扩展名依次尝试多种格式', () {
      const md = '## 用户\nhi\n## 助手\nhello\n';
      final convs = ChatExportParser.parse(md, filename: 'export.dat');
      expect(convs.length, 1);
      expect(convs.first.messages.length, 2);
    });
  });
}
