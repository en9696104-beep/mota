import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mota/data/models/ai_model.dart';

/// 四种架构真实可用 + LFM 厂商契约。
void main() {
  late List<AiModel> models;

  setUpAll(() {
    final raw = File('assets/store_data.json').readAsStringSync();
    models = (jsonDecode(raw) as List<dynamic>)
        .map((e) => AiModel.fromJson(e as Map<String, dynamic>))
        .whereType<AiModel>()
        .toList();
  });

  group('四种架构', () {
    test('每种架构都有 20+ 真实模型', () {
      for (final format in ModelFormat.values) {
        final count = models.where((m) => m.format == format).length;
        expect(count, greaterThanOrEqualTo(20),
            reason: '${format.label} 架构只有 $count 个模型');
      }
    });

    test('筛选架构维度可见全部四种', () {
      final present = models.map((m) => m.format).toSet();
      expect(present, ModelFormat.values.toSet());
    });

    test('MNN 模型权重与配置成对提供', () {
      final mnn = models.where((m) => m.format == ModelFormat.mnn).toList();
      expect(mnn, isNotEmpty);
      for (final m in mnn) {
        expect(m.downloadUrl, endsWith('.mnn.weight'),
            reason: '${m.id} 主链接不是 MNN 权重');
        expect(m.projectorUrl, isNotNull,
            reason: '${m.id} 缺 MNN 配置文件');
        expect(m.projectorUrl, endsWith('llm.mnn'),
            reason: '${m.id} 配套文件不是 llm.mnn');
        expect(m.projectorSizeMB, greaterThan(0));
      }
    });

    test('LiteRT 模型为单文件 .litertlm', () {
      final litert = models.where((m) => m.format == ModelFormat.litert).toList();
      for (final m in litert) {
        expect(m.downloadUrl, endsWith('.litertlm'),
            reason: '${m.id} 不是 LiteRT 单文件模型');
      }
    });

    test('Apple 模型为 Core ML 组件且带配套文件', () {
      final apple = models.where((m) => m.format == ModelFormat.apple).toList();
      for (final m in apple) {
        expect(m.downloadUrl, endsWith('.mlmodel'),
            reason: '${m.id} 不是 Core ML 模型');
        expect(m.description, contains('Apple 引擎适配中'),
            reason: '${m.id} 缺引擎适配说明');
      }
      expect(apple.any((m) => m.hasCapability(ModelCapability.asr)), isTrue);
    });

    test('非 GGUF 模型都标注适配中', () {
      for (final m in models.where((m) => m.format != ModelFormat.gguf)) {
        expect(m.tags, contains('适配中'), reason: '${m.id} 未标注适配中');
      }
    });
  });

  group('LFM 厂商', () {
    test('LFM 有 20+ 真实模型且覆盖多架构', () {
      final lfm = models.where((m) => m.vendor == 'LFM').toList();
      expect(lfm.length, greaterThanOrEqualTo(20));
      final formats = lfm.map((m) => m.format).toSet();
      expect(formats, contains(ModelFormat.gguf));
      expect(formats, contains(ModelFormat.mnn));
      expect(formats.length, greaterThanOrEqualTo(2));
      for (final m in lfm) {
        expect(m.name, contains(RegExp(r'LFM[23]')),
            reason: '${m.name} 不是 LFM 系列');
      }
    });
  });

  group('字节跳动厂商', () {
    test('字节跳动有 20+ 模型且覆盖多个真实系列', () {
      final bd = models.where((m) => m.vendor == '字节跳动').toList();
      expect(bd.length, greaterThanOrEqualTo(20),
          reason: '字节跳动只有 ${bd.length} 个模型');
      final names = bd.map((m) => m.name).join(' ');
      for (final series in <String>[
        'Seed-Coder',
        'Seed-OSS',
        'UI-TARS',
        'SeedVR',
      ]) {
        expect(names, contains(series), reason: '缺少字节跳动 $series 系列');
      }
      for (final m in bd) {
        expect(m.downloadUrl, isNotNull);
        expect(Uri.parse(m.downloadUrl!).host, contains('hf-mirror.com'),
            reason: '${m.name} 下载地址非法');
      }
    });

    test('字节跳动视觉模型（UI-TARS）均带投影器', () {
      final bdVision = models
          .where((m) =>
              m.vendor == '字节跳动' && m.hasCapability(ModelCapability.vision))
          .toList();
      expect(bdVision, isNotEmpty);
      for (final m in bdVision) {
        expect(m.projectorUrl, isNotNull, reason: '${m.name} 缺投影器');
        expect(m.projectorSizeMB, greaterThan(0));
      }
    });
  });

  test('数据无重复 id', () {
    final ids = models.map((m) => m.id).toList();
    expect(ids.length, ids.toSet().length);
  });
}
