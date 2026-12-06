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

/// 生成 [count] 个同维度取值的模型（id 唯一）
List<AiModel> _many(
  int count, {
  required String Function(int index) domain,
  String vendor = 'V',
}) {
  return List<AiModel>.generate(
    count,
    (i) => _model(id: 'm$i', domain: domain(i), vendor: vendor),
  );
}

void main() {
  group('optionsWithMinCount', () {
    test('保留达到阈值的选项，隐藏不足 20 个模型的选项', () {
      final models = <AiModel>[
        ..._many(25, domain: (_) => '文本'),
        ..._many(3, domain: (_) => '音频').map(
          (m) => _model(id: '${m.id}-a', domain: '音频'),
        ),
      ];
      final visible = optionsWithMinCount(
        models: models,
        options: const <String>['文本', '音频'],
        selector: (m) => m.domain,
      );
      expect(visible, <String>['文本']);
    });

    test('全部选项都不足阈值时回退展示全部，避免维度整体消失', () {
      final models = _many(5, domain: (_) => '文本');
      final visible = optionsWithMinCount(
        models: models,
        options: const <String>['文本', '视频'],
        selector: (m) => m.domain,
      );
      expect(visible, <String>['文本', '视频']);
    });

    test('忽略空值与空字符串，不产生幽灵选项', () {
      final models = <AiModel>[
        ..._many(21, domain: (_) => '文本'),
        _model(id: 'blank', domain: ''),
      ];
      final visible = optionsWithMinCount(
        models: models,
        options: const <String>['文本', ''],
        selector: (m) => m.domain,
      );
      expect(visible, <String>['文本']);
    });

    test('阈值可调：minCount=3 时小样本选项也会露出', () {
      final models = <AiModel>[
        ..._many(4, domain: (_) => '文本'),
        ..._many(3, domain: (_) => '音频'),
      ];
      final visible = optionsWithMinCount(
        models: models,
        options: const <String>['文本', '音频'],
        selector: (m) => m.domain,
        minCount: 3,
      );
      expect(visible, <String>['文本', '音频']);
    });
  });

  group('capabilitiesWithMinCount / formatsWithMinCount', () {
    test('能力维度按 effectiveCapabilities 计数并过滤', () {
      final models = <AiModel>[
        ...List<AiModel>.generate(
          22,
          (i) => _model(id: 'c$i', capabilities: [ModelCapability.chat]),
        ),
        ...List<AiModel>.generate(
          2,
          (i) => _model(id: 't$i', capabilities: [ModelCapability.tts]),
        ),
      ];
      final visible = capabilitiesWithMinCount(models);
      expect(visible, contains(ModelCapability.chat));
      expect(visible, isNot(contains(ModelCapability.tts)));
    });

    test('能力维度无达标项时回退全部', () {
      final models = List<AiModel>.generate(
        2,
        (i) => _model(id: 'x$i', capabilities: [ModelCapability.ocr]),
      );
      expect(capabilitiesWithMinCount(models), ModelCapability.values);
    });

    test('架构维度只保留有量产的架构', () {
      final models = <AiModel>[
        ...List<AiModel>.generate(24, (i) => _model(id: 'g$i')),
        ...List<AiModel>.generate(
          2,
          (i) => _model(id: 'n$i', format: ModelFormat.mnn),
        ),
      ];
      final visible = formatsWithMinCount(models);
      expect(visible, <ModelFormat>[ModelFormat.gguf]);
    });
  });

  group('商店数据完整性', () {
    late List<AiModel> models;

    setUpAll(() {
      final raw = File('assets/store_data.json').readAsStringSync();
      final list = jsonDecode(raw) as List<dynamic>;
      models = list
          .map((e) => AiModel.fromJson(e as Map<String, dynamic>))
          .toList();
    });

    test('模型 id 唯一且必填字段非空', () {
      expect(models.length, greaterThanOrEqualTo(800));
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

    // 每个"会露出来的"选项都必须有 ≥20 个模型，保证点进去不空
    void expectNoEmptyOption(
      String label,
      Iterable<String> visible,
      int Function(String option) countOf,
    ) {
      expect(visible, isNotEmpty, reason: '$label 维度没有任何选项');
      for (final option in visible) {
        expect(
          countOf(option),
          greaterThanOrEqualTo(20),
          reason: '$label / $option 只有 ${countOf(option)} 个模型',
        );
      }
    }

    test('领域筛选每个可见选项都有 20+ 模型', () {
      final options = models.map((m) => m.domain).toSet().toList();
      final visible = optionsWithMinCount(
        models: models,
        options: options,
        selector: (m) => m.domain,
      );
      expectNoEmptyOption(
        '领域',
        visible,
        (o) => models.where((m) => m.domain == o).length,
      );
    });

    test('垂直筛选每个可见选项都有 20+ 模型', () {
      final options = models.map((m) => m.vertical).toSet().toList();
      final visible = optionsWithMinCount(
        models: models,
        options: options,
        selector: (m) => m.vertical,
      );
      expectNoEmptyOption(
        '垂直',
        visible,
        (o) => models.where((m) => m.vertical == o).length,
      );
    });

    test('厂商筛选每个可见选项都有 20+ 模型', () {
      final options = models.map((m) => m.vendor).toSet().toList();
      final visible = optionsWithMinCount(
        models: models,
        options: options,
        selector: (m) => m.vendor,
      );
      expectNoEmptyOption(
        '厂商',
        visible,
        (o) => models.where((m) => m.vendor == o).length,
      );
    });

    test('协议筛选每个可见选项都有 20+ 模型', () {
      final options = models.map((m) => m.license).toSet().toList();
      final visible = optionsWithMinCount(
        models: models,
        options: options,
        selector: (m) => m.license,
      );
      expectNoEmptyOption(
        '协议',
        visible,
        (o) => models.where((m) => m.license == o).length,
      );
    });

    test('能力 / 架构 / 体积每个可见档位都有 20+ 模型', () {
      for (final c in capabilitiesWithMinCount(models)) {
        expect(
          models.where((m) => m.effectiveCapabilities.contains(c)).length,
          greaterThanOrEqualTo(20),
          reason: '能力 / ${c.label} 不足 20 个模型',
        );
      }
      for (final f in formatsWithMinCount(models)) {
        expect(
          models.where((m) => m.format == f).length,
          greaterThanOrEqualTo(20),
          reason: '架构 / ${f.label} 不足 20 个模型',
        );
      }
      for (final b in SizeBucket.values) {
        final count = models.where((m) => b.matches(m.sizeInGB)).length;
        expect(count, greaterThanOrEqualTo(20), reason: '体积 / ${b.label} 不足 20 个模型');
      }
    });
  });
}
