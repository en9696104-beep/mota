import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mota/data/models/ai_model.dart';

/// 商店数据「可用性」静态契约。
///
/// 网络可达性由离线校验脚本保证（HEAD 全量 200）；本测试守住数据结构层面
/// 的可下载性：每个模型必须有合法远程直链、架构与文件后缀匹配、
/// 投影器同域、体积/字段完整、无重复 id。
void main() {
  late List<AiModel> models;

  setUpAll(() {
    final raw = File('assets/store_data.json').readAsStringSync();
    models = (jsonDecode(raw) as List<dynamic>)
        .map((e) => AiModel.fromJson(e as Map<String, dynamic>))
        .toList();
  });

  group('下载地址完整性', () {
    test('每个模型都有合法远程直链', () {
      for (final m in models) {
        final url = m.downloadUrl;
        expect(url, isNotNull, reason: '${m.id} 无下载地址');
        final uri = Uri.tryParse(url!);
        expect(uri, isNotNull, reason: '${m.id} URL 非法: $url');
        expect(uri!.hasScheme, isTrue, reason: '${m.id} URL 无 scheme');
        expect(
          uri.host,
          anyOf(contains('hf-mirror.com'), contains('huggingface.co'),
              contains('modelscope.cn')),
          reason: '${m.id} URL 非已知主机: ${uri.host}',
        );
        expect(uri.path, contains('/resolve/'),
            reason: '${m.id} URL 非直链格式: $url');
      }
    });

    test('主文件后缀与架构格式一致', () {
      for (final m in models) {
        final path = Uri.parse(m.downloadUrl!).path.toLowerCase();
        switch (m.format) {
          case ModelFormat.gguf:
            expect(path.endsWith('.gguf'), isTrue,
                reason: '${m.id} GGUF 后缀不符');
          case ModelFormat.mnn:
            expect(path.endsWith('.mnn.weight') || path.endsWith('.mnn'),
                isTrue,
                reason: '${m.id} MNN 后缀不符');
          case ModelFormat.litert:
            expect(path.endsWith('.litertlm') || path.endsWith('.tflite'),
                isTrue,
                reason: '${m.id} LiteRT 后缀不符');
          case ModelFormat.apple:
            expect(path.endsWith('.mlmodel') || path.endsWith('.mlpackage'),
                isTrue,
                reason: '${m.id} Apple 后缀不符');
        }
      }
    });

    test('投影器地址同主机、直链合法', () {
      for (final m in models.where((m) => m.needsProjector)) {
        final main = Uri.parse(m.downloadUrl!);
        final proj = Uri.tryParse(m.projectorUrl!);
        expect(proj, isNotNull, reason: '${m.id} 投影器 URL 非法');
        expect(proj!.host, main.host,
            reason: '${m.id} 投影器与主机不同源: ${proj.host} vs ${main.host}');
        expect(proj.path, contains('/resolve/'),
            reason: '${m.id} 投影器非直链');
      }
    });
  });

  group('数据完整性', () {
    test('无重复 id', () {
      final ids = models.map((m) => m.id).toList();
      expect(ids.length, ids.toSet().length);
    });

    test('体积与参数字段完整且非负', () {
      for (final m in models) {
        expect(m.sizeInGB, greaterThan(0),
            reason: '${m.name} 体积为 0');
        expect(m.params, isNotEmpty, reason: '${m.name} 参数量为空');
        expect(m.vendor, isNotEmpty, reason: '${m.name} 厂商为空');
      }
    });

    test('下载地址无查询参数残留（避免签名过期）', () {
      for (final m in models) {
        final uri = Uri.parse(m.downloadUrl!);
        expect(uri.query, isEmpty,
            reason: '${m.id} 主链接含查询串: ${uri.query}');
      }
    });
  });
}
