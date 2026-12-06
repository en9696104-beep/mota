import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mota/work/models/work_permission.dart';
import 'package:mota/work/services/desktop_gui_commands.dart';
import 'package:mota/work/services/desktop_gui_executor.dart';

void main() {
  group('GUI 命令构造（纯逻辑）', () {
    test('Linux 点击：坐标四舍五入、参数不经 shell', () {
      final cmd = GuiCommandBuilder.linuxClick(100.6, 200.4);
      expect(cmd.executable, 'xdotool');
      expect(cmd.arguments, contains('101'));
      expect(cmd.arguments, contains('200'));
      expect(cmd.arguments, contains('1'));
    });

    test('Linux 右键 / 双击使用正确按键与重复次数', () {
      final right = GuiCommandBuilder.linuxClick(1, 2, button: 3);
      expect(right.arguments, contains('3'));
      final dbl = GuiCommandBuilder.linuxClick(1, 2, repeat: 2);
      final repeatIdx = dbl.arguments.indexOf('--repeat');
      expect(dbl.arguments[repeatIdx + 1], '2');
    });

    test('热键别名规范化：cmd→super、enter→Return', () {
      expect(GuiCommandBuilder.normalizeHotkey('cmd+shift+v'), 'super+shift+v');
      expect(GuiCommandBuilder.normalizeHotkey('CTRL + Enter'), 'CTRL+Return');
    });

    test('按键别名规范化', () {
      expect(GuiCommandBuilder.normalizeKey('esc'), 'Escape');
      expect(GuiCommandBuilder.normalizeKey('return'), 'Return');
      expect(GuiCommandBuilder.normalizeKey('f5'), 'f5');
    });

    test('Linux 输入文本把文本作为整体参数（防注入）', () {
      final cmd = GuiCommandBuilder.linuxTypeText('hello; rm -rf /');
      expect(cmd.arguments.last, 'hello; rm -rf /');
      expect(cmd.arguments, contains('type'));
    });

    test('SendKeys 特殊字符被转义', () {
      expect(GuiCommandBuilder.sendKeysEscape('a+b'), 'a{+}b');
      expect(GuiCommandBuilder.sendKeysEscape('(x)'), '{(}x{)}');
    });

    test('截图候选命令覆盖多个工具，含目标路径', () {
      const path = '/tmp/shot.png';
      final cmds = GuiCommandBuilder.linuxScreenshot(path);
      expect(cmds.length, greaterThanOrEqualTo(2));
      expect(cmds.every((c) => c.arguments.contains(path)), isTrue);
    });

    test('Windows 截图命令含 System.Drawing 与保存路径', () {
      final cmd = GuiCommandBuilder.winScreenshot('C:\\shot.png');
      expect(cmd.executable, 'powershell');
      expect(cmd.arguments.join(' '), contains('CopyFromScreen'));
      expect(cmd.arguments.join(' '), contains('Png'));
    });
  });

  group('GUI 执行器分发（注入 runner，不真机操作）', () {
    late List<GuiCommand> captured;
    late DesktopGuiExecutor executor;

    setUp(() {
      captured = <GuiCommand>[];
      executor = DesktopGuiExecutor(
        platform: WorkGuiPlatform.linux,
        runner: (exe, args) async {
          captured.add(GuiCommand(exe, args));
          return ProcessResult(0, 0, '', '');
        },
      );
    });

    const tier = WorkPermissionTier(
      id: 'desktop_control',
      label: '桌面操控',
      description: '',
      capabilities: {
        WorkCapability.readFiles,
        WorkCapability.controlUi,
        WorkCapability.deviceInfo,
      },
    );
    const viewOnly = WorkPermissionTier(
      id: 'view_only',
      label: '仅查看',
      description: '',
      capabilities: {WorkCapability.readFiles},
    );

    test('click 走 xdotool 并带坐标', () async {
      final r = await executor.execute('click', tier, args: {'x': 10, 'y': 20});
      expect(r.ok, isTrue);
      expect(captured.single.executable, 'xdotool');
      expect(captured.single.arguments, contains('10'));
    });

    test('缺少坐标时失败且不执行命令', () async {
      final r = await executor.execute('click', tier);
      expect(r.ok, isFalse);
      expect(captured, isEmpty);
    });

    test('hotkey 规范化后执行', () async {
      final r = await executor.execute(
        'hotkey',
        tier,
        args: {'combo': 'ctrl+c'},
      );
      expect(r.ok, isTrue);
      expect(captured.single.arguments, contains('ctrl+c'));
    });

    test('type_text 执行且文本完整', () async {
      const text = '你好 MOTA';
      final r = await executor.execute(
        'type_text',
        tier,
        args: {'text': text},
      );
      expect(r.ok, isTrue);
      expect(captured.single.arguments, contains(text));
    });

    test('仅查看档位拒绝 GUI 动作（二次防线）', () async {
      final r = await executor.execute('click', viewOnly, args: {'x': 1, 'y': 2});
      expect(r.ok, isFalse);
      expect(captured, isEmpty);
    });

    test('未登记动作被拒绝', () async {
      final r = await executor.execute('fly', tier);
      expect(r.ok, isFalse);
    });

    test('list_windows 返回进程输出', () async {
      executor = DesktopGuiExecutor(
        platform: WorkGuiPlatform.linux,
        runner: (exe, args) async => ProcessResult(0, 0, 'win1\nwin2', ''),
      );
      final r = await executor.execute('list_windows', tier);
      expect(r.ok, isTrue);
      expect(r.output, contains('win1'));
    });

    test('截图走候选工具并返回 data URI（用临时文件模拟）', () async {
      executor = DesktopGuiExecutor(
        platform: WorkGuiPlatform.linux,
        runner: (exe, args) async {
          // 第一个候选命令写入一个最小 PNG 头，模拟截图成功
          final path = args.last;
          await File(path).writeAsBytes(<int>[
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          ]);
          return ProcessResult(0, 0, '', '');
        },
      );
      final r = await executor.execute('screenshot', tier);
      expect(r.ok, isTrue);
      expect(r.output, startsWith('data:image/png;base64,'));
      final b64 = r.output.substring('data:image/png;base64,'.length);
      final bytes = base64Decode(b64);
      expect(bytes.first, 0x89);
    });
  });

  group('权限矩阵', () {
    test('桌面 GUI 动作登记为 controlUi', () {
      for (final action in <String>[
        'screenshot', 'click', 'type_text', 'hotkey', 'list_windows',
      ]) {
        expect(WorkCapabilities.ofAction(action), WorkCapability.controlUi);
      }
    });

    test('仅查看档位不允许 GUI，桌面操控/完全权限允许', () {
      final viewOnly = WorkPermissions.tierById('view_only')!;
      final control = WorkPermissions.tierById('desktop_control')!;
      final full = WorkPermissions.tierById('full_access')!;
      expect(WorkCapabilities.allows(viewOnly, 'click'), isFalse);
      expect(WorkCapabilities.allows(control, 'click'), isTrue);
      expect(WorkCapabilities.allows(full, 'screenshot'), isTrue);
    });

    test('桌面档位包含桌面操控与完全权限', () {
      final ids = WorkPermissions.desktopTiers.map((t) => t.id).toList();
      expect(ids, contains('desktop_control'));
      expect(ids, contains('full_access'));
    });
  });
}
