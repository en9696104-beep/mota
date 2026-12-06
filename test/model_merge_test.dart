import 'package:flutter_test/flutter_test.dart';
import 'package:mota/data/models/ai_model.dart';
import 'package:mota/services/model_repository.dart';
import 'package:mota/services/update_checker.dart';

AiModel _m(String id, {String vendor = 'V', int stars = 0}) => AiModel(
  id: id,
  name: id,
  author: vendor,
  params: '7B',
  sizeInGB: 4,
  quant: 'Q4_K_M',
  tags: const <String>[],
  colorIndex: 0,
  vendor: vendor,
  domain: '文本',
  vertical: '通用',
  license: 'Apache 2.0',
  githubStars: stars,
);

void main() {
  group('ModelRepository.mergeById', () {
    test('远端覆盖同 id 条目并追加新模型', () {
      final bundled = <AiModel>[_m('a'), _m('b')];
      final remote = <AiModel>[_m('b', vendor: '新厂商'), _m('c')];
      final merged = ModelRepository.mergeById(bundled, remote);
      expect(merged.map((m) => m.id), containsAll(<String>['a', 'b', 'c']));
      expect(merged.length, 3);
      expect(merged.firstWhere((m) => m.id == 'b').vendor, '新厂商');
    });

    test('远端是旧版本（模型更少）时不会丢内置模型', () {
      // 典型场景：远端源仍是 103 个模型的旧快照
      final bundled = List<AiModel>.generate(30, (i) => _m('m$i'));
      final stale = List<AiModel>.generate(3, (i) => _m('m$i'));
      final merged = ModelRepository.mergeById(bundled, stale);
      expect(merged.length, 30);
    });

    test('远端空列表不影响内置数据', () {
      final bundled = <AiModel>[_m('a')];
      expect(ModelRepository.mergeById(bundled, const <AiModel>[]).length, 1);
    });
  });

  group('版本比较', () {
    test('多源取最高版本所依赖的比较规则', () {
      expect(UpdateChecker.isNewer('3.5.0', '3.4.0'), isTrue);
      expect(UpdateChecker.isNewer('v3.5.0', '3.4.9'), isTrue);
      expect(UpdateChecker.isNewer('3.4.0', '3.4.0'), isFalse);
      expect(UpdateChecker.isNewer('3.4.0', '3.5.0'), isFalse);
      expect(UpdateChecker.isNewer('3.10.0', '3.9.9'), isTrue);
    });
  });
}
