import 'package:flutter_test/flutter_test.dart';
import 'package:mota/services/import/chat_export_parser.dart';
import 'package:mota/services/import/import_service.dart';

/// 消息配对为轮次的纯逻辑测试
void main() {
  ImportedMessage msg(String role, String content, [DateTime? time]) =>
      ImportedMessage(role: role, content: content, time: time);

  group('pairMessages', () {
    test('一问一答配对', () {
      final pairs = ImportService.pairMessages([
        msg('user', '你好'),
        msg('assistant', '你好呀'),
        msg('user', '再见'),
        msg('assistant', '拜拜'),
      ]);
      expect(pairs.length, 2);
      expect(pairs[0].user, '你好');
      expect(pairs[0].assistant, '你好呀');
      expect(pairs[1].user, '再见');
      expect(pairs[1].assistant, '拜拜');
    });

    test('连续 assistant 合并到同一轮', () {
      final pairs = ImportService.pairMessages([
        msg('user', '讲两点'),
        msg('assistant', '第一点'),
        msg('assistant', '第二点'),
      ]);
      expect(pairs.length, 1);
      expect(pairs.first.assistant, contains('第一点'));
      expect(pairs.first.assistant, contains('第二点'));
    });

    test('没有回答的提问保留为空回复轮', () {
      final pairs = ImportService.pairMessages([msg('user', '有人吗')]);
      expect(pairs.length, 1);
      expect(pairs.first.user, '有人吗');
      expect(pairs.first.assistant, '');
    });

    test('独立 assistant 消息保留（提问侧留空）', () {
      final pairs = ImportService.pairMessages([msg('assistant', '开场白')]);
      expect(pairs.length, 1);
      expect(pairs.first.user, '');
      expect(pairs.first.assistant, '开场白');
    });

    test('system 消息不单独成轮', () {
      final pairs = ImportService.pairMessages([
        msg('system', '你是助手'),
        msg('user', 'hi'),
        msg('assistant', 'hello'),
      ]);
      expect(pairs.length, 1);
      expect(pairs.first.user, 'hi');
    });

    test('保留用户消息时间', () {
      final time = DateTime(2024, 3, 9, 12);
      final pairs = ImportService.pairMessages([msg('user', 'hi', time)]);
      expect(pairs.first.time, time);
    });
  });
}
