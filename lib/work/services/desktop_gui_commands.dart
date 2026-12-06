/// 桌面 GUI 命令构造 —— 纯逻辑，便于单元测试（不真正执行）
///
/// 按平台把「语义动作」翻译成系统命令。所有命令都通过进程参数数组传递，
/// 不拼接 shell 字符串，避免命令注入（用户输入只作为参数值）。
/// - Linux：xdotool（鼠标/键盘）+ wmctrl（窗口）+ import/scrot（截图）
/// - macOS：osascript（鼠标/键盘/窗口）+ screencapture（截图）
/// - Windows：PowerShell + user32 P/Invoke + System.Drawing（截图）
library;

import 'dart:io';

/// 一条待执行命令（参数数组，不经 shell 拼接）
class GuiCommand {
  const GuiCommand(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;

  @override
  String toString() => '$executable ${arguments.join(' ')}';
}

/// 平台分支的 GUI 命令构造器
abstract final class GuiCommandBuilder {
  /// 把热键名规范化为 xdotool key 序列：'ctrl+shift+v' → 'ctrl+shift+v'
  /// 同时兼容常见别名（cmd/meta/win/ctrl/alt/shift/enter 等）。
  static String normalizeHotkey(String raw) {
    final map = <String, String>{
      'cmd': 'super',
      'command': 'super',
      'win': 'super',
      'meta': 'super',
      'option': 'alt',
      'return': 'Return',
      'enter': 'Return',
      'esc': 'Escape',
      'escape': 'Escape',
      'del': 'Delete',
      'space': 'space',
      'spacebar': 'space',
    };
    return raw
        .trim()
        .split(RegExp(r'\s*\+\s*'))
        .where((s) => s.isNotEmpty)
        .map((k) => map[k.toLowerCase()] ?? k)
        .join('+');
  }

  /// 单个按键名规范化
  static String normalizeKey(String raw) {
    final k = raw.trim().toLowerCase();
    const map = <String, String>{
      'enter': 'Return',
      'return': 'Return',
      'esc': 'Escape',
      'escape': 'Escape',
      'tab': 'Tab',
      'space': 'space',
      'backspace': 'BackSpace',
      'delete': 'Delete',
      'del': 'Delete',
      'up': 'Up',
      'down': 'Down',
      'left': 'Left',
      'right': 'Right',
      'home': 'Home',
      'end': 'End',
      'pageup': 'Prior',
      'pagedown': 'Next',
    };
    return map[k] ?? raw.trim();
  }

  /// 点击命令（Linux xdotool）
  static GuiCommand linuxClick(num x, num y, {int button = 1, int repeat = 1}) {
    final args = <String>[
      'mousemove',
      '${x.round()}',
      '${y.round()}',
      'click',
      '--repeat',
      '$repeat',
      '--delay',
      '120',
      '$button',
    ];
    return GuiCommand('xdotool', args);
  }

  /// 移动鼠标（Linux）
  static GuiCommand linuxMoveMouse(num x, num y) => GuiCommand('xdotool', <String>[
    'mousemove',
    '${x.round()}',
    '${y.round()}',
  ]);

  /// 拖拽（Linux）
  static GuiCommand linuxDrag(
    num x1,
    num y1,
    num x2,
    num y2, {
    int durationMs = 400,
  }) => GuiCommand('xdotool', <String>[
    'mousemove',
    '${x1.round()}',
    '${y1.round()}',
    'mousedown',
    '1',
    'mousemove',
    '--sync',
    '${x2.round()}',
    '${y2.round()}',
    'sleep',
    (durationMs / 1000).toStringAsFixed(2),
    'mouseup',
    '1',
  ]);

  /// 滚动（Linux）：button 4 上滚 / 5 下滚，重复次数 = 格数
  static GuiCommand linuxScroll(num x, num y, int clicks) => GuiCommand(
    'xdotool',
    <String>[
      'mousemove',
      '${x.round()}',
      '${y.round()}',
      'click',
      '--repeat',
      '${clicks.abs()}',
      '--delay',
      '60',
      clicks >= 0 ? '4' : '5',
    ],
  );

  /// 输入文本（Linux）：文本作为参数整体传入，不经 shell
  static GuiCommand linuxTypeText(String text) =>
      GuiCommand('xdotool', <String>['type', '--clearmodifiers', '--delay', '12', text]);

  /// 组合键（Linux）
  static GuiCommand linuxHotkey(String combo) =>
      GuiCommand('xdotool', <String>['key', '--clearmodifiers', normalizeHotkey(combo)]);

  /// 单键（Linux）
  static GuiCommand linuxKeyPress(String key) =>
      GuiCommand('xdotool', <String>['key', normalizeKey(key)]);

  /// 窗口列表（Linux）
  static const GuiCommand linuxListWindows =
      GuiCommand('wmctrl', <String>['-l']);

  /// 激活窗口（Linux）
  static GuiCommand linuxActivateWindow(String title) =>
      GuiCommand('wmctrl', <String>['-a', title]);

  /// 打开应用/文件（Linux）
  static GuiCommand linuxOpenApp(String target) =>
      GuiCommand('xdg-open', <String>[target]);

  /// 截图候选命令（Linux）：按可用性依次尝试，第一个成功生成文件即可
  static List<GuiCommand> linuxScreenshot(String path) => <GuiCommand>[
    GuiCommand('import', <String>['-window', 'root', path]),
    GuiCommand('scrot', <String>['-o', path]),
    GuiCommand('gnome-screenshot', <String>['-f', path]),
  ];

  // ---------------------------------------------------------------- macOS

  /// macOS 用 AppleScript 点击（System Events 需辅助功能授权）
  static GuiCommand macClick(num x, num y) => GuiCommand(
    'osascript',
    <String>[
      '-e',
      'tell application "System Events" to click at {$x, $y}',
    ],
  );

  static GuiCommand macRightClick(num x, num y) => GuiCommand(
    'osascript',
    <String>[
      '-e',
      'tell application "System Events" to click at {$x, $y} using {control down}',
    ],
  );

  static GuiCommand macTypeText(String text) {
    // AppleScript 字符串转义：反斜杠与双引号
    final escaped = text.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
    return GuiCommand(
      'osascript',
      <String>['-e', 'tell application "System Events" to keystroke "$escaped"'],
    );
  }

  static GuiCommand macHotkey(String combo) {
    final parts = normalizeHotkey(combo)
        .split('+')
        .map((k) => k.toLowerCase())
        .toList();
    final modifiers = <String>[];
    var key = '';
    for (final p in parts) {
      switch (p) {
        case 'super':
          modifiers.add('command down');
        case 'ctrl':
          modifiers.add('control down');
        case 'alt':
          modifiers.add('option down');
        case 'shift':
          modifiers.add('shift down');
        default:
          key = p;
      }
    }
    final using = modifiers.isEmpty ? '' : ' using {${modifiers.join(', ')}}';
    return GuiCommand(
      'osascript',
      <String>[
        '-e',
        'tell application "System Events" to keystroke "$key"$using',
      ],
    );
  }

  static const GuiCommand macListWindows = GuiCommand(
    'osascript',
    <String>[
      '-e',
      'tell application "System Events" to get name of every window of every process',
    ],
  );

  static GuiCommand macOpenApp(String target) =>
      GuiCommand('open', <String>[target]);

  static GuiCommand macScreenshot(String path) =>
      GuiCommand('screencapture', <String>['-x', path]);

  // ---------------------------------------------------------------- Windows

  static String _psEscape(String s) =>
      s.replaceAll("'", "''");

  static GuiCommand winClick(num x, num y, {bool right = false}) {
    final down = right ? 0x0008 : 0x0002; // RIGHTDOWN / LEFTDOWN
    final up = right ? 0x0010 : 0x0004; // RIGHTUP / LEFTUP
    final script = '''
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class M{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,uint x,uint y,uint d,int e);}'
[M]::SetCursorPos(${x.round()},${y.round()});[M]::mouse_event($down,0,0,0,0);[M]::mouse_event($up,0,0,0,0)''';
    return GuiCommand('powershell', <String>['-NoProfile', '-Command', script]);
  }

  static GuiCommand winMoveMouse(num x, num y) {
    final script = '''
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class M{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);}'
[M]::SetCursorPos(${x.round()},${y.round()})''';
    return GuiCommand('powershell', <String>['-NoProfile', '-Command', script]);
  }

  static GuiCommand winDrag(num x1, num y1, num x2, num y2) {
    final script = '''
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class M{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,uint x,uint y,uint d,int e);}'
[M]::SetCursorPos(${x1.round()},${y1.round()});[M]::mouse_event(0x0002,0,0,0,0);Start-Sleep -Milliseconds 200;[M]::SetCursorPos(${x2.round()},${y2.round()});[M]::mouse_event(0x0004,0,0,0,0)''';
    return GuiCommand('powershell', <String>['-NoProfile', '-Command', script]);
  }

  static GuiCommand winScroll(num x, num y, int clicks) {
    final wheelDelta = (clicks >= 0 ? 120 : -120) * clicks.abs();
    final script = '''
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class M{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,uint x,uint y,uint d,int e);}'
[M]::SetCursorPos(${x.round()},${y.round()});[M]::mouse_event(0x0800,0,0,$wheelDelta,0)''';
    return GuiCommand('powershell', <String>['-NoProfile', '-Command', script]);
  }

  /// SendKeys 特殊字符转义：+ ^ % ~ ( ) { } [ ] 需包进 {} 
  static String sendKeysEscape(String text) {
    const specials = <String>{
      '+', '^', '%', '~', '(', ')', '{', '}', '[', ']',
    };
    final buf = StringBuffer();
    for (final c in text.split('')) {
      if (specials.contains(c)) {
        buf.write('{$c}');
      } else {
        buf.write(c);
      }
    }
    return buf.toString();
  }

  static GuiCommand winTypeText(String text) {
    final escaped = _psEscape(sendKeysEscape(text));
    return GuiCommand(
      'powershell',
      <String>[
        '-NoProfile',
        '-Command',
        '\$w=New-Object -ComObject WScript.Shell;\$w.SendKeys(\'$escaped\')',
      ],
    );
  }

  static GuiCommand winHotkey(String combo) {
    // SendKeys: ^=ctrl %=alt +=shift；win 键用 ^{ESC} 近似（开始菜单）
    final parts = normalizeHotkey(combo)
        .split('+')
        .map((k) => k.toLowerCase())
        .toList();
    final buf = StringBuffer();
    for (final p in parts) {
      switch (p) {
        case 'ctrl':
          buf.write('^');
        case 'alt':
          buf.write('%');
        case 'shift':
          buf.write('+');
        case 'super':
          buf.write('^{ESC}');
        default:
          buf.write(sendKeysEscape(normalizeKey(p)));
      }
    }
    final escaped = _psEscape(buf.toString());
    return GuiCommand(
      'powershell',
      <String>[
        '-NoProfile',
        '-Command',
        '\$w=New-Object -ComObject WScript.Shell;\$w.SendKeys(\'$escaped\')',
      ],
    );
  }

  static GuiCommand winKeyPress(String key) =>
      winHotkey(normalizeKey(key));

  static const GuiCommand winListWindows = GuiCommand(
    'powershell',
    <String>[
      '-NoProfile',
      '-Command',
      'Get-Process | Where-Object {\$_.MainWindowTitle -ne \'\'} | Select-Object Id,MainWindowTitle | Format-Table -AutoSize',
    ],
  );

  static GuiCommand winActivateWindow(String title) {
    final t = _psEscape(title);
    return GuiCommand(
      'powershell',
      <String>[
        '-NoProfile',
        '-Command',
        '\$w=New-Object -ComObject WScript.Shell;\$w.AppActivate(\'$t\')',
      ],
    );
  }

  static GuiCommand winOpenApp(String target) {
    final t = _psEscape(target);
    return GuiCommand(
      'powershell',
      <String>['-NoProfile', '-Command', "Start-Process '$t'"],
    );
  }

  static GuiCommand winScreenshot(String path) {
    final p = _psEscape(path);
    return GuiCommand(
      'powershell',
      <String>[
        '-NoProfile',
        '-Command',
        'Add-Type -AssemblyName System.Windows.Forms;Add-Type -AssemblyName System.Drawing;'
        '\$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;'
        '\$bmp=New-Object System.Drawing.Bitmap(\$b.Width,\$b.Height);'
        '\$g=[System.Drawing.Graphics]::FromImage(\$bmp);'
        '\$g.CopyFromScreen(\$b.Location,[System.Drawing.Point]::Empty,\$b.Size);'
        '\$bmp.Save(\'$p\',[System.Drawing.Imaging.ImageFormat]::Png);'
        '\$g.Dispose();\$bmp.Dispose()',
      ],
    );
  }

  /// 当前平台枚举（供执行器选择分支；可注入以便测试）
  static WorkGuiPlatform detectPlatform() {
    if (Platform.isLinux) return WorkGuiPlatform.linux;
    if (Platform.isMacOS) return WorkGuiPlatform.macos;
    if (Platform.isWindows) return WorkGuiPlatform.windows;
    return WorkGuiPlatform.unsupported;
  }
}

/// GUI 平台（与 WorkPlatform 解耦，便于单测注入）
enum WorkGuiPlatform {
  linux('Linux'),
  macos('macOS'),
  windows('Windows'),
  unsupported('不支持的平台');

  const WorkGuiPlatform(this.label);
  final String label;
}
