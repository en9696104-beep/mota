import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mota/controllers/store_controller.dart';
import 'package:mota/data/models/ai_model.dart';
import 'package:mota/data/models/filter_options.dart';

AiModel _model({
  String id = 'm',
  String vendor = 'V',
  String domain = '文本',
  String vertical = '通用',
  String license = 'Apache 2.0',
  double size = 4,
  ModelFormat format = ModelFormat.gguf,
  List<ModelCapability> capabilities = const <ModelCapability>[],
}) {
  return AiModel(
    id: id,
    name: id,
    author: vendor,
    params: '7B',
    sizeInGB: size,
    quant: 'Q4_K_M',
    tags: const <String>[],
    colorIndex: 0,
    vendor: vendor,
    domain: domain,
    vertical: vertical,
    license: license,
    githubStars: 0,
    format: format,
    capabilities: capabilities,
  );
}

void main() {
  group('筛选选项全部可见', () {
    test('optionsWithMinCount 返回全部选项，不再隐藏小样本', () {
      final models = <AiModel>[
        _model(id: 'a', domain: '文本'),
        _model(id: 'b', domain: '音频'),
      ];
      final result = optionsWithMinCount(
        models: models,
        options: const <String>['文本', '音频'],
        selector: (m) => m.domain,
      );
      expect(result, <String>['文本', '音频']);
    });

    test('能力维度返回全部枚举值；架构维度返回数据中实际存在的架构', () {
      expect(capabilitiesWithMinCount(const <AiModel>[]),
          ModelCapability.values);
      expect(formatsWithMinCount(const <AiModel>[]), <ModelFormat>[ModelFormat.gguf]);
      expect(
        formatsWithMinCount([_model(id: 'x', format: ModelFormat.mnn)]),
        <ModelFormat>[ModelFormat.mnn],
      );
    });

    test('countFor 正确统计每个选项的模型数', () {
      final models = <AiModel>[
        _model(id: 'a', vendor: 'A'),
        _model(id: 'b', vendor: 'A'),
        _model(id: 'c', vendor: 'B'),
      ];
      expect(countFor(models: models, option: 'A', selector: (m) => m.vendor), 2);
      expect(countFor(models: models, option: 'B', selector: (m) => m.vendor), 1);
    });
  });

  group('商店数据完整性（真实约束：每个选项都有 20+ 模型）', () {
    late List<AiModel> models;

    setUpAll(() {
      final raw = File('assets/store_data.json').readAsStringSync();
      final list = jsonDecode(raw) as List<dynamic>;
      models = list
          .map((e) => AiModel.fromJson(e as Map<String, dynamic>))
          .toList();
    });

    test('模型 id 唯一且必填字段非空', () {
      expect(models.length, greaterThanOrEqualTo(900));
      final ids = models.map((m) => m.id).toSet();
      expect(ids.length, models.length, reason: '存在重复 id');
      for (final m in models) {
        expect(m.id.trim(), isNotEmpty);
        expect(m.name.trim(), isNotEmpty);
        expect(m.vendor.trim(), isNotEmpty);
        expect(m.domain.trim(), isNotEmpty);
        expect(m.vertical.trim(), isNotEmpty);
        expect(m.license.trim(), isNotEmpty);
        expect(m.downloadUrl, isNotNull, reason: '${m.id} 缺少下载地址');
        expect(m.sizeInGB, greaterThan(0));
      }
    });

    /// 所有选项（不再有"隐藏"概念）都必须 ≥20 个模型，
    /// 这样 UI 全量展示时每个点进去都有内容。
    void expectEveryOptionHas20(
      String label,
      Iterable<String> options,
      int Function(String option) countOf,
    ) {
      expect(options, isNotEmpty, reason: '$label 维度没有任何选项');
      for (final option in options) {
        expect(
          countOf(option),
          greaterThanOrEqualTo(20),
          reason: '$label / $option 只有 ${countOf(option)} 个模型（应 ≥20）',
        );
      }
    }

    test('领域：每个选项都有 20+ 模型', () {
      expectEveryOptionHas20(
        '领域',
        models.map((m) => m.domain).toSet(),
        (o) => models.where((m) => m.domain == o).length,
      );
    });

    test('垂直：每个选项都有 20+ 模型', () {
      expectEveryOptionHas20(
        '垂直',
        models.map((m) => m.vertical).toSet(),
        (o) => models.where((m) => m.vertical == o).length,
      );
    });

    test('厂商：每个选项都有 20+ 模型（含 OpenAI / LFM / 字节跳动）', () {
      expectEveryOptionHas20(
        '厂商',
        models.map((m) => m.vendor).toSet(),
        (o) => models.where((m) => m.vendor == o).length,
      );
      for (final vendor in <String>['OpenAI', 'LFM', '字节跳动']) {
        expect(models.where((m) => m.vendor == vendor).length,
            greaterThanOrEqualTo(20),
            reason: '$vendor 不足 20');
      }
    });

    test('协议：每个选项都有 20+ 模型（含 CreativeML / EXAONE）', () {
      expectEveryOptionHas20(
        '协议',
        models.map((m) => m.license).toSet(),
        (o) => models.where((m) => m.license == o).length,
      );
      for (final license in <String>[
        'CreativeML OpenRAIL++-M',
        'EXAONE License',
      ]) {
        expect(models.where((m) => m.license == license).length,
            greaterThanOrEqualTo(20),
            reason: '$license 不足 20');
      }
    });

    test('能力：每个选项都有 20+ 模型（含 tts）', () {
      for (final c in ModelCapability.values) {
        final count = models.where((m) => m.effectiveCapabilities.contains(c)).length;
        expect(count, greaterThanOrEqualTo(20),
            reason: '能力 / ${c.label} 只有 $count 个模型');
      }
    });

    test('架构与体积：每个档位都有 20+ 模型', () {
      // 四种架构（GGUF / MNN / LiteRT / Apple）均已补齐真实模型
      for (final f in ModelFormat.values) {
        final count = models.where((m) => m.format == f).length;
        expect(count, greaterThanOrEqualTo(20),
            reason: '架构 / ${f.label} 只有 $count 个模型');
      }
      for (final b in SizeBucket.values) {
        final count = models.where((m) => b.matches(m.sizeInGB)).length;
        expect(count, greaterThanOrEqualTo(20),
            reason: '体积 / ${b.label} 只有 $count 个模型');
      }
    });
  });
}
