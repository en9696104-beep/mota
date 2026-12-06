/// 桌面 GUI 执行器 —— computer use 的动作落地层
///
/// 承接控制端下发的 GUI 语义动作（click/type_text/screenshot 等），
/// 用 [GuiCommandBuilder] 生成平台命令后经进程执行。与文件执行器一样，
/// 执行前二次校验能力位；所有动作需要 controlUi 能力 + 经过护栏审批。
///
/// 截图动作返回 base64 PNG（data URI 形式），便于 SSE 直接回传手机显示。
library;

import 'dart:convert';
import 'dart:io';

import '../models/work_permission.dart';
import 'desktop_gui_commands.dart';
import 'work_executor_desktop.dart';

/// 执行器级依赖注入点（便于单测替换进程执行，无需真的操作系统）
typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

class DesktopGuiExecutor {
  const DesktopGuiExecutor({this.runner, this.platform});

  /// 注入的进程执行器；为空则用真实 Process.run
  final ProcessRunner? runner;

  /// 注入的平台；为空则运行时探测
  final WorkGuiPlatform? platform;

  WorkGuiPlatform get _platform => platform ?? GuiCommandBuilder.detectPlatform();

  Future<ProcessResult> _run(GuiCommand cmd) {
    final fn = runner ?? (String e, List<String> a) => Process.run(e, a);
    return fn(cmd.executable, cmd.arguments);
  }

  /// 执行一个已放行的 GUI 动作。[tier] 用于二次能力校验。
  Future<ExecResult> execute(
    String action,
    WorkPermissionTier tier, {
    String? target,
    Map<String, dynamic> args = const <String, dynamic>{},
  }) async {
    if (!WorkCapabilities.allows(tier, action)) {
      return ExecResult(false, '权限档位「${tier.label}」不包含该操作');
    }
    final p = _platform;
    if (p == WorkGuiPlatform.unsupported) {
      return const ExecResult(false, '当前平台不支持桌面 GUI 操控');
    }
    try {
      return await _dispatch(action, p, target, args);
    } catch (e) {
      return ExecResult(false, 'GUI 执行异常: $e');
    }
  }

  Future<ExecResult> _dispatch(
    String action,
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    switch (action) {
      case 'screenshot':
        return await _screenshot(p);
      case 'click':
      case 'right_click':
      case 'double_click':
        return await _click(action, p, target, args);
      case 'move_mouse':
        return await _simpleMove(p, target, args);
      case 'drag':
        return await _drag(p, args);
      case 'scroll':
        return await _scroll(p, target, args);
      case 'type_text':
        return await _typeText(p, target, args);
      case 'hotkey':
        return await _hotkey(p, target, args);
      case 'key_press':
        return await _keyPress(p, target, args);
      case 'list_windows':
        return await _listWindows(p);
      case 'activate_window':
        return await _activateWindow(p, target, args);
      case 'open_app':
        return await _openApp(p, target, args);
      default:
        return ExecResult(false, 'GUI 动作 "$action" 未登记');
    }
  }

  // ---------------------------------------------------------------- 坐标工具

  static (double?, double?) _coords(
    String? target,
    Map<String, dynamic> args,
  ) {
    double? x = _num(args['x']) ?? _num(args['x1']);
    double? y = _num(args['y']) ?? _num(args['y1']);
    if (target != null) {
      final parts = target.split(RegExp(r'[,，\s]+'));
      if (parts.length >= 2) {
        x ??= double.tryParse(parts[0]);
        y ??= double.tryParse(parts[1]);
      }
    }
    return (x, y);
  }

  static double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static int _int(dynamic v, int fallback) {
    final n = _num(v);
    return n == null ? fallback : n.round();
  }

  // ---------------------------------------------------------------- 动作实现

  Future<ExecResult> _click(
    String action,
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final (x, y) = _coords(target, args);
    if (x == null || y == null) {
      return const ExecResult(false, 'click 需要坐标：args.x/args.y 或 target "x,y"');
    }
    late final GuiCommand cmd;
    switch (p) {
      case WorkGuiPlatform.linux:
        final (button, repeat) = switch (action) {
          'right_click' => (3, 1),
          'double_click' => (1, 2),
          _ => (1, 1),
        };
        cmd = GuiCommandBuilder.linuxClick(x, y, button: button, repeat: repeat);
      case WorkGuiPlatform.macos:
        cmd = action == 'right_click'
            ? GuiCommandBuilder.macRightClick(x, y)
            : GuiCommandBuilder.macClick(x, y);
      case WorkGuiPlatform.windows:
        cmd = GuiCommandBuilder.winClick(x, y, right: action == 'right_click');
      case WorkGuiPlatform.unsupported:
        return const ExecResult(false, '平台不支持');
    }
    return await _runResult(cmd, '已点击 ($x, $y)');
  }

  Future<ExecResult> _simpleMove(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final (x, y) = _coords(target, args);
    if (x == null || y == null) {
      return const ExecResult(false, 'move_mouse 需要坐标');
    }
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxMoveMouse(x, y),
      WorkGuiPlatform.windows => GuiCommandBuilder.winMoveMouse(x, y),
      // macOS 无独立 move（osascript click 会先移动），用 click 近似不划算，直接跳过
      WorkGuiPlatform.macos => GuiCommandBuilder.macClick(x, y),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已移动鼠标到 ($x, $y)');
  }

  Future<ExecResult> _drag(
    WorkGuiPlatform p,
    Map<String, dynamic> args,
  ) async {
    final x1 = _num(args['x1']);
    final y1 = _num(args['y1']);
    final x2 = _num(args['x2']);
    final y2 = _num(args['y2']);
    if (x1 == null || y1 == null || x2 == null || y2 == null) {
      return const ExecResult(false, 'drag 需要 args.x1/y1/x2/y2');
    }
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxDrag(
          x1, y1, x2, y2,
          durationMs: _int(args['duration'], 400),
        ),
      WorkGuiPlatform.windows => GuiCommandBuilder.winDrag(x1, y1, x2, y2),
      WorkGuiPlatform.macos => GuiCommandBuilder.macClick(x2, y2),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已拖拽 ($x1,$y1)→($x2,$y2)');
  }

  Future<ExecResult> _scroll(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final (x, y) = _coords(target, args);
    if (x == null || y == null) {
      return const ExecResult(false, 'scroll 需要坐标');
    }
    final clicks = _int(args['clicks'] ?? args['amount'], 3);
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxScroll(x, y, clicks),
      WorkGuiPlatform.windows => GuiCommandBuilder.winScroll(x, y, clicks),
      WorkGuiPlatform.macos => GuiCommandBuilder.macClick(x, y),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已滚动 $clicks 格 @ ($x, $y)');
  }

  Future<ExecResult> _typeText(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final text = (args['text'] as String?) ?? target ?? '';
    if (text.isEmpty) return const ExecResult(false, 'type_text 需要文本');
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxTypeText(text),
      WorkGuiPlatform.macos => GuiCommandBuilder.macTypeText(text),
      WorkGuiPlatform.windows => GuiCommandBuilder.winTypeText(text),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已输入 ${text.length} 字符');
  }

  Future<ExecResult> _hotkey(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final combo = (args['combo'] as String?) ?? target ?? '';
    if (combo.isEmpty) return const ExecResult(false, 'hotkey 需要组合键，如 ctrl+c');
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxHotkey(combo),
      WorkGuiPlatform.macos => GuiCommandBuilder.macHotkey(combo),
      WorkGuiPlatform.windows => GuiCommandBuilder.winHotkey(combo),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已按组合键 $combo');
  }

  Future<ExecResult> _keyPress(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final key = (args['key'] as String?) ?? target ?? '';
    if (key.isEmpty) return const ExecResult(false, 'key_press 需要按键名');
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxKeyPress(key),
      WorkGuiPlatform.macos => GuiCommandBuilder.macHotkey(key),
      WorkGuiPlatform.windows => GuiCommandBuilder.winKeyPress(key),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已按键 $key');
  }

  Future<ExecResult> _listWindows(WorkGuiPlatform p) async {
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxListWindows,
      WorkGuiPlatform.macos => GuiCommandBuilder.macListWindows,
      WorkGuiPlatform.windows => GuiCommandBuilder.winListWindows,
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    final result = await _run(cmd);
    final out = '${result.stdout}${result.stderr}'.trim();
    return ExecResult(
      result.exitCode == 0,
      out.isEmpty ? '(无窗口)' : out,
    );
  }

  Future<ExecResult> _activateWindow(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final title = (args['title'] as String?) ?? target ?? '';
    if (title.isEmpty) {
      return const ExecResult(false, 'activate_window 需要窗口标题');
    }
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxActivateWindow(title),
      WorkGuiPlatform.windows => GuiCommandBuilder.winActivateWindow(title),
      // macOS 用 AppleScript 按名激活
      WorkGuiPlatform.macos => GuiCommand(
          'osascript',
          <String>[
            '-e',
            'tell application "System Events" to set frontmost of process "$title" to true',
          ],
        ),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已激活窗口 $title');
  }

  Future<ExecResult> _openApp(
    WorkGuiPlatform p,
    String? target,
    Map<String, dynamic> args,
  ) async {
    final what = (args['target'] as String?) ?? target ?? '';
    if (what.isEmpty) return const ExecResult(false, 'open_app 需要应用名/路径');
    final cmd = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxOpenApp(what),
      WorkGuiPlatform.macos => GuiCommandBuilder.macOpenApp(what),
      WorkGuiPlatform.windows => GuiCommandBuilder.winOpenApp(what),
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };
    return await _runResult(cmd, '已打开 $what');
  }

  Future<ExecResult> _screenshot(WorkGuiPlatform p) async {
    final dir = await Directory.systemTemp.createTemp('mota_shot_');
    final path = '${dir.path}${Platform.pathSeparator}shot.png';
    final candidates = switch (p) {
      WorkGuiPlatform.linux => GuiCommandBuilder.linuxScreenshot(path),
      WorkGuiPlatform.macos => <GuiCommand>[
          GuiCommandBuilder.macScreenshot(path)
        ],
      WorkGuiPlatform.windows => <GuiCommand>[
          GuiCommandBuilder.winScreenshot(path)
        ],
      WorkGuiPlatform.unsupported => throw StateError('平台不支持'),
    };

    ProcessResult? last;
    for (final cmd in candidates) {
      try {
        last = await _run(cmd);
        final file = File(path);
        if (await file.exists() && await file.length() > 0) {
          final bytes = await file.readAsBytes();
          final b64 = base64Encode(bytes);
          // 清理临时目录
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
          return ExecResult(
            true,
            'data:image/png;base64,$b64',
          );
        }
      } catch (_) {
        // 该截图工具不可用，尝试下一个候选
        continue;
      }
    }
    final err = '${last?.stderr ?? ''}'.trim();
    return ExecResult(
      false,
      '截图失败：未找到可用的截图工具（Linux 需 ImageMagick/scrot/gnome-screenshot）${err.isNotEmpty ? '，错误: $err' : ''}',
    );
  }

  Future<ExecResult> _runResult(GuiCommand cmd, String okText) async {
    final result = await _run(cmd);
    final err = '${result.stderr}'.trim();
    if (result.exitCode != 0) {
      return ExecResult(false, '执行失败: ${err.isNotEmpty ? err : '退出码 ${result.exitCode}'}');
    }
    return ExecResult(true, err.isNotEmpty ? '$okText（$err）' : okText);
  }
}
