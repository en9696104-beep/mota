import 'package:flutter_test/flutter_test.dart';
import 'package:mota/work/models/work_permission.dart';
import 'package:mota/work/services/work_planner.dart';

void main() {
  group('规划器 GUI 动作', () {
    test('桌面动作在目录/标签中登记', () {
      for (final a in <String>[
        'screenshot', 'click', 'type_text', 'hotkey', 'list_windows', 'open_app',
      ]) {
        expect(WorkPlanner.actionCatalogText, contains(a), reason: '目录缺 $a');
        expect(WorkPlanner.labelOf(a), isNot(a), reason: '缺中文标签 $a');
      }
    });

    test('桌面端动作列表含 GUI、不含 tap', () {
      final actions = WorkPlanner.actionsForPlatform(WorkPlatform.linux);
      expect(actions, contains('click'));
      expect(actions, contains('screenshot'));
      expect(actions, isNot(contains('tap')));
    });

    test('移动端动作列表含 tap、不含 click', () {
      final actions = WorkPlanner.actionsForPlatform(WorkPlatform.android);
      expect(actions, contains('tap'));
      expect(actions, isNot(contains('click')));
    });

    test('parseSteps 保留桌面 GUI 动作与坐标参数', () {
      const raw = '''
```json
[{"action":"screenshot","reason":"看屏幕","args":{}},
 {"action":"click","reason":"点按钮","args":{"x":320,"y":480}}]
```
''';
      final steps = WorkPlanner.parseSteps(raw);
      expect(steps, isNotNull);
      expect(steps!.length, 2);
      expect(steps[1].action, 'click');
      expect(steps[1].args['x'], 320);
    });
  });
}
