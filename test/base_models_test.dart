import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mota/data/models/ai_model.dart';
import 'package:mota/i18n/app_translations.dart';

/// Base（预训练底座）分类契约：
/// 1. 是一个真实可筛的垂直分类，且有 20+ 模型；
/// 2. GPT-1 / GPT-2 全系列齐全；
/// 3. Base 绝不能被当作传统对话模型；
/// 4. 每个 Base 条目都带醒目的非对话警告。
void main() {
  late List<AiModel> models;
  late List<AiModel> bases;

  setUpAll(() {
    final raw = File('assets/store_data.json').readAsStringSync();
    final list = jsonDecode(raw) as List<dynamic>;
    models = list
        .map((e) => AiModel.fromJson(e as Map<String, dynamic>))
        .whereType<AiModel>()
        .toList();
    bases = models.where((m) => m.vertical == 'Base').toList();
  });

  group('Base 分类数据', () {
    test('Base 是垂直分类且有 20+ 模型', () {
      expect(bases.length, greaterThanOrEqualTo(20),
          reason: 'Base 分类模型不足 20');
      expect(models.map((m) => m.vertical).toSet(), contains('Base'));
    });

    test('GPT-1 系列包含 tiny-shakespeare 与 GPT-1.5-High', () {
      final ids = bases.map((m) => m.id).join('|');
      expect(ids, contains('tiny-shakespeare-gpt1l'));
      expect(ids, contains('gpt-1-5-high'));
      expect(bases.where((m) => m.name.startsWith('GPT-1')).length,
          greaterThanOrEqualTo(10));
    });

    test('GPT-2 全系列四个规格齐全', () {
      for (final series in <String>['124M', 'Medium', 'Large', 'XL']) {
        expect(
          bases.any((m) => m.name.contains('GPT-2') && m.name.contains(series)),
          isTrue,
          reason: 'GPT-2 $series 缺失',
        );
      }
      expect(bases.where((m) => m.name.contains('GPT-2')).length,
          greaterThanOrEqualTo(20));
    });

    test('其他主流模型也补齐了 BASE 版本', () {
      for (final family in <String>[
        'Mistral 7B Base',
        'Qwen2.5 7B Base',
        'Qwen3 8B Base',
        'Llama 3.2 1B Base',
        'Phi-4 Base',
      ]) {
        expect(bases.any((m) => m.name.startsWith(family)), isTrue,
            reason: '$family 的 BASE 版本缺失');
      }
    });

    test('所有 Base 模型都标记 foundation 且不带 chat 能力', () {
      for (final m in bases) {
        expect(m.isBase, isTrue, reason: '${m.id} 未标记为 Base');
        expect(m.effectiveCapabilities, contains(ModelCapability.foundation),
            reason: '${m.id} 缺少 foundation 能力');
        expect(m.effectiveCapabilities, isNot(contains(ModelCapability.chat)),
            reason: '${m.id} 被误标为对话模型');
      }
      expect(
        models.where((m) => m.effectiveCapabilities.contains(
              ModelCapability.foundation,
            )).length,
        greaterThanOrEqualTo(20),
      );
    });

    test('每个 Base 模型的描述都带非对话警告', () {
      for (final m in bases) {
        expect(m.description, contains('并非传统对话模型'),
            reason: '${m.id} 缺少非对话警告');
        expect(m.downloadUrl, contains('/resolve/main/'),
            reason: '${m.id} 下载地址格式异常');
      }
    });
  });

  group('Base 能力推导', () {
    AiModel sample({
      required String vertical,
      List<String> capabilities = const <String>[],
    }) {
      return AiModel.fromJson(<String, dynamic>{
        'id': 'test-$vertical',
        'name': 'Test',
        'vertical': vertical,
        'domain': '文本',
        'capabilities': capabilities,
      });
    }

    test('vertical=Base 即使未声明能力也不会推导成对话模型', () {
      final m = sample(vertical: 'Base');
      expect(m.isBase, isTrue);
      expect(m.effectiveCapabilities, <ModelCapability>[
        ModelCapability.foundation,
      ]);
    });

    test('普通文本模型仍具备对话能力', () {
      final m = sample(vertical: '通用');
      expect(m.isBase, isFalse);
      expect(m.effectiveCapabilities, contains(ModelCapability.chat));
    });
  });

  group('警告文案', () {
    test('卡片、对话框与筛选提示的文案已登记英文映射', () {
      final en = AppTranslations().keys['en_US']!;
      for (final key in <String>[
        '基础模型',
        'Base · 并非传统对话模型',
        '并非传统对话模型',
        '仍要进入',
        'Base 是预训练底座：直接对话通常只会续写文本，不会按指令回答问题。仍要进入对话吗？',
        'Base 并非传统对话模型，直接对话通常只会续写文本而非回答问题。',
      ]) {
        expect(en.containsKey(key), isTrue, reason: '缺少映射: $key');
      }
    });
  });
}
