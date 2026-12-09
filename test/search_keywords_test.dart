import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mota/controllers/store_controller.dart';
import 'package:mota/data/models/ai_model.dart';

AiModel _model({
  required String id,
  required String name,
  String vendor = 'V',
  String description = '',
  List<String> tags = const <String>[],
  ModelFormat format = ModelFormat.gguf,
  List<ModelCapability> capabilities = const <ModelCapability>[],
  String domain = '文本',
  String vertical = '通用',
  String params = '7B',
  String quant = 'Q4_K_M',
}) {
  return AiModel(
    id: id,
    name: name,
    author: vendor,
    params: params,
    sizeInGB: 4,
    quant: quant,
    tags: tags,
    colorIndex: 0,
    vendor: vendor,
    domain: domain,
    vertical: vertical,
    license: 'Apache 2.0',
    githubStars: 0,
    description: description,
    format: format,
    capabilities: capabilities,
  );
}

void main() {
  group('关键词拆分', () {
    test('空格 / 逗号 / 顿号 / 全角空格均可分隔', () {
      expect(
        StoreController.splitKeywords('qwen 视觉,代码、base'),
        unorderedEquals(<String>['qwen', '视觉', '代码', 'base']),
      );
    });

    test('重复词去重、空词忽略', () {
      expect(
        StoreController.splitKeywords('  qwen   qwen  ,  ,vision  '),
        unorderedEquals(<String>['qwen', 'vision']),
      );
    });

    test('空关键词返回空列表', () {
      expect(StoreController.splitKeywords('   '), isEmpty);
      expect(StoreController.splitKeywords(''), isEmpty);
    });
  });

  group('同义词展开', () {
    test('已登记关键词展开为候选，未登记仅返回自身', () {
      expect(StoreController.expandKeyword('视觉'),
          containsAll(<String>['视觉', 'vision', 'vlm']));
      expect(StoreController.expandKeyword('mnn'), contains('mnn'));
      expect(StoreController.expandKeyword('qwen3'), <String>['qwen3']);
    });

    test('字节跳动厂商别名展开（字节 / bytedance / 豆包 / seed）', () {
      for (final word in <String>['字节跳动', '字节', 'bytedance', '豆包', 'seed']) {
        expect(
          StoreController.expandKeyword(word),
          containsAll(<String>['字节跳动', 'bytedance']),
          reason: '关键词 $word 未展开为字节跳动同义词',
        );
      }
    });
  });

  group('搜索索引', () {
    test('包含名称/厂商/标签/能力/架构/参数/量化全部可检索字段', () {
      final m = _model(
        id: 'llama-3b-q4',
        name: 'Llama3-3B',
        vendor: 'Meta',
        tags: const <String>['官方', '代码'],
        format: ModelFormat.gguf,
        capabilities: const <ModelCapability>[ModelCapability.code],
        params: '3B',
        quant: 'Q4_K_M',
      );
      final idx = m.searchIndex;
      expect(idx, contains('llama3-3b'));
      expect(idx, contains('meta'));
      expect(idx, contains('代码'));
      expect(idx, contains('gguf'));
      expect(idx, contains('3b'));
      expect(idx, contains('q4_k_m'));
    });
  });

  group('多关键词 AND 匹配', () {
    final models = <AiModel>[
      _model(
        id: 'a',
        name: 'Qwen3-VL-8B',
        vendor: '阿里云 Qwen',
        format: ModelFormat.gguf,
        capabilities: const <ModelCapability>[ModelCapability.vision],
        tags: const <String>['视觉', '图像理解'],
      ),
      _model(
        id: 'b',
        name: 'Qwen3-Coder-30B',
        vendor: '阿里云 Qwen',
        capabilities: const <ModelCapability>[ModelCapability.code],
        tags: const <String>['代码'],
      ),
      _model(
        id: 'c',
        name: 'LFM2-MNN',
        vendor: 'LFM',
        format: ModelFormat.mnn,
        tags: const <String>['适配中'],
      ),
    ];

    test('单关键词命中名称', () {
      final c = StoreController();
      c.searchQuery.value = 'coder';
      expect(c.searchKeywords, <String>['coder']);
      expect(c.matchesKeywords(models[1]), isTrue);
      expect(c.matchesKeywords(models[0]), isFalse);
    });

    test('多关键词 AND：全部命中才通过', () {
      final c = StoreController();
      c.searchQuery.value = 'qwen 视觉';
      expect(c.matchesKeywords(models[0]), isTrue);
      expect(c.matchesKeywords(models[1]), isFalse);
    });

    test('同义词命中：输入 vision 命中视觉模型', () {
      final c = StoreController();
      c.searchQuery.value = 'vision';
      expect(c.matchesKeywords(models[0]), isTrue);
      expect(c.matchesKeywords(models[2]), isFalse);
    });

    test('架构关键词：输入 mnn 命中 MNN 模型', () {
      final c = StoreController();
      c.searchQuery.value = 'mnn';
      expect(c.matchesKeywords(models[2]), isTrue);
      expect(c.matchesKeywords(models[0]), isFalse);
    });

    test('大小写不敏感', () {
      final c = StoreController();
      c.searchQuery.value = 'QWEN VISION';
      expect(c.matchesKeywords(models[0]), isTrue);
    });

    test('空搜索匹配全部', () {
      final c = StoreController();
      expect(c.matchesKeywords(models[0]), isTrue);
      expect(c.matchesKeywords(models[1]), isTrue);
    });
  });

  group('真实数据可检索性', () {
    test('全量模型 searchIndex 非空且可命中自身名称', () {
      final raw = File('assets/store_data.json').readAsStringSync();
      final models = (jsonDecode(raw) as List<dynamic>)
          .map((e) => AiModel.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(models.length, greaterThan(1000));
      for (final m in models) {
        expect(m.searchIndex, isNotEmpty, reason: '${m.id} 搜索索引为空');
        final token = m.name.split(RegExp(r'[\s·(]')).first.toLowerCase();
        if (token.isNotEmpty) {
          expect(m.searchIndex, contains(token),
              reason: '${m.name} 搜索索引不含自身名称');
        }
      }
    });
  });
}
