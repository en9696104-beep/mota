import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_js/flutter_js.dart';

import 'dsh_models.dart';

/// DSH 插件 QuickJS 运行时。
///
/// 每次发现/调用在独立 isolate 中新建 QuickJS 实例：
/// 1. 注入 `defineTool` 全局函数与 `ctx.tools.register` 桥（替代
///    `@deepseek-ai/dsh-tools` 依赖，插件源码中的 import 语句会被剥离）；
/// 2. 执行插件源码并调用 `apply(ctx)`，收集注册的工具；
/// 3. 工具调用通过 Promise 包装 + 任务队列轮询，兼容同步与异步 execute。
///
/// 安全边界与 JsSandboxService 一致：无网络、无文件系统、无 Dart 桥接
/// （插件拿不到宿主能力），256KB JS 栈上限 + Dart 看门狗超时强杀。
class DshRuntime {
  DshRuntime._();
  static final DshRuntime instance = DshRuntime._();

  static const String _consoleChannel = 'MotaDshConsole';
  static const int _stackSize = 256 * 1024;

  /// 发现插件注册的工具清单（install / enable 时调用）
  Future<List<DshToolDef>> discoverTools(
    String pluginSource, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final result = await _run(_DshTask(
      pluginSource: pluginSource,
      mode: _DshMode.discover,
      timeout: timeout,
    ));
    if (!result.ok) {
      throw DshPluginException(result.error ?? '插件加载失败');
    }
    final decoded = jsonDecode(result.value ?? '[]');
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((m) => DshToolDef.fromJson(m.cast<String, dynamic>()))
        .where((t) => t.name.isNotEmpty)
        .toList();
  }

  /// 调用插件工具
  Future<DshToolResult> callTool({
    required String pluginSource,
    required String toolName,
    required Map<String, dynamic> arguments,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    return _run(_DshTask(
      pluginSource: pluginSource,
      mode: _DshMode.call,
      toolName: toolName,
      argsJson: jsonEncode(arguments),
      timeout: timeout,
    ));
  }

  Future<DshToolResult> _run(_DshTask task) async {
    final completer = Completer<DshToolResult>();
    final port = ReceivePort();
    Isolate? isolate;
    Timer? watchdog;

    void finish(DshToolResult result) {
      if (completer.isCompleted) return;
      watchdog?.cancel();
      completer.complete(result);
      port.close();
    }

    port.listen((message) {
      if (message is Map) {
        finish(DshToolResult(
          ok: message['ok'] == true,
          value: message['value']?.toString(),
          error: message['error']?.toString(),
          output: message['output']?.toString() ?? '',
        ));
      } else {
        finish(const DshToolResult(ok: false, error: '沙箱返回了无法识别的结果'));
      }
    });

    try {
      isolate = await Isolate.spawn(_isolateEntry, _DshEnvelope(task, port.sendPort));
    } catch (e) {
      finish(DshToolResult(ok: false, error: '插件沙箱启动失败: $e'));
      return completer.future;
    }

    watchdog = Timer(task.timeout, () {
      isolate?.kill(priority: Isolate.immediate);
      finish(const DshToolResult(
        ok: false,
        timedOut: true,
        error: '插件执行超时，已被强制终止',
      ));
    });

    return completer.future;
  }

  // ---------- isolate 内部 ----------

  static void _isolateEntry(_DshEnvelope envelope) async {
    final task = envelope.task;
    final logs = <String>[];
    try {
      final runtime = QuickJsRuntime2(stackSize: _stackSize);
      runtime.onMessage(_consoleChannel, (dynamic args) {
        final list = args is List ? args : <dynamic>[args];
        final parts = list.map((e) => e?.toString() ?? '').toList();
        if (parts.isNotEmpty) parts.removeAt(0);
        logs.add(parts.join(' '));
      });

      // 1. 预注入：defineTool + ctx 桥 + CommonJS 容器
      runtime.evaluate(_prelude);

      // 2. 插件源码 ESM → 普通脚本（剥离 import / export）
      runtime.evaluate(transformSource(task.pluginSource), sourceUrl: 'dsh-plugin.js');

      // 3. 调用 apply(ctx)：支持同步 / 异步、多种导出形态
      final applied = await _awaitApply(runtime, task.timeout);
      if (!applied.ok) {
        _reply(envelope, DshToolResult(
          ok: false,
          error: applied.error,
          output: logs.join('\n'),
        ));
        return;
      }

      if (task.mode == _DshMode.discover) {
        final defs = runtime.evaluate(
          '__mota_safe_stringify(__mota_tools.map(function(t){return {name:String(t.name),description:String(t.description==null?"":t.description),parameters:(t.parameters==null?{}:t.parameters)}}))',
        );
        if (defs.isError) {
          _reply(envelope, DshToolResult(
            ok: false,
            error: '读取工具清单失败：${defs.stringResult}',
            output: logs.join('\n'),
          ));
          return;
        }
        _reply(envelope, DshToolResult(
          ok: true,
          value: defs.stringResult,
          output: logs.join('\n'),
        ));
        return;
      }

      // 4. 工具调用（Promise 包装，兼容同步 / 异步 execute）
      runtime.evaluate('''
        var __mota_state = {done:false, ok:true, value:null, error:null};
        var __mota_target = __mota_find_tool(${jsonEncode(task.toolName)});
        if (!__mota_target) {
          __mota_state.done = true; __mota_state.ok = false;
          __mota_state.error = '工具未注册：${task.toolName}';
        } else if (typeof __mota_target.execute !== 'function') {
          __mota_state.done = true; __mota_state.ok = false;
          __mota_state.error = '工具未提供可执行的 execute/handler 函数：${task.toolName}';
        } else {
          Promise.resolve().then(function(){
            return __mota_target.execute(JSON.parse(${jsonEncode(task.argsJson)}), ctx);
          }).then(function(r){
            __mota_state.done = true; __mota_state.value = (r === undefined ? null : r);
          }, function(e){
            __mota_state.done = true; __mota_state.ok = false;
            __mota_state.error = String(e && e.message ? e.message : e);
          });
        }
      ''');

      // 轮询任务队列直到 Promise 完成
      final deadline = DateTime.now().add(task.timeout);
      while (true) {
        runtime.executePendingJob();
        final state = runtime.evaluate('__mota_safe_stringify(__mota_state)');
        if (state.isError) {
          _reply(envelope, DshToolResult(
            ok: false,
            error: '读取工具执行状态失败：${state.stringResult}',
            output: logs.join('\n'),
          ));
          return;
        }
        final decoded = jsonDecode(state.stringResult);
        if (decoded is Map && decoded['done'] == true) {
          final ok = decoded['ok'] == true;
          if (!ok) {
            _reply(envelope, DshToolResult(
              ok: false,
              error: '工具执行异常：${decoded['error']}',
              output: logs.join('\n'),
            ));
            return;
          }
          final valueEval = runtime.evaluate('__mota_safe_stringify(__mota_state.value)');
          _reply(envelope, DshToolResult(
            ok: true,
            value: valueEval.isError ? null : valueEval.stringResult,
            output: logs.join('\n'),
          ));
          return;
        }
        if (DateTime.now().isAfter(deadline)) {
          _reply(envelope, DshToolResult(
            ok: false,
            timedOut: true,
            error: '工具执行超时',
            output: logs.join('\n'),
          ));
          return;
        }
        // 让出事件循环：给 QuickJS 的 dispatch / microtask 处理机会
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    } catch (e) {
      _reply(envelope, DshToolResult(
        ok: false,
        error: '插件沙箱内部错误: $e',
        output: logs.join('\n'),
      ));
    }
  }

  static void _reply(_DshEnvelope envelope, DshToolResult result) {
    envelope.replyTo.send({
      'ok': result.ok,
      'value': result.value,
      'error': result.error,
      'output': result.output,
    });
  }

  /// 预注入脚本：defineTool 全局 + ctx 桥 + CommonJS 容器。
  ///
  /// 兼容 DSH 插件的多种写法：
  /// - `defineTool({ name, description, parameters|inputSchema|schema, execute|handler|run|fn })`
  /// - `defineTool(name, description, parameters, execute)` 位置参数
  /// - `defineTool(name, execute)`
  /// - `ctx.tools.register(...)` / `ctx.tools.add(...)` / `ctx.tools.define(...)`
  /// - `ctx.command(name, desc, handler)` / `ctx.commands.register(...)`
  /// - `ctx.on(event, handler)`（收集事件名，不主动触发）
  /// - `ctx.logger` / `ctx.config` / `ctx.storage`（内存态）
  /// - CommonJS：`module.exports = { apply }` / `exports.apply`
  static const String _prelude = r'''
var __mota_tools = [];
var __mota_commands = [];
var __mota_events = [];
var __mota_storage = {};
var __mota_config = {};

var module = { exports: {} };
var exports = module.exports;

function __mota_safe_stringify(v) {
  try {
    var s = JSON.stringify(v);
    return (s === undefined ? 'null' : s);
  } catch (e) {
    try { return JSON.stringify(String(v)); } catch (e2) { return '"<unserializable>"'; }
  }
}

function __mota_pick_tool(def) {
  if (!def || typeof def !== 'object' || !def.name) return null;
  var params = def.parameters || def.inputSchema || def.schema || def.params || { type: 'object', properties: {} };
  var exec = def.execute || def.handler || def.run || def.fn || def.call || def.invoke;
  return {
    name: String(def.name),
    description: String(def.description == null ? (def.desc == null ? '' : def.desc) : def.description),
    parameters: params,
    execute: exec
  };
}

function __mota_add_tool(def) {
  var t = __mota_pick_tool(def);
  if (!t) return null;
  for (var i = 0; i < __mota_tools.length; i++) {
    if (__mota_tools[i].name === t.name) return __mota_tools[i];
  }
  __mota_tools.push(t);
  return t;
}

function defineTool(a, b, c, d) {
  var def = null;
  if (a && typeof a === 'object') {
    def = a;
  } else if (typeof a === 'string') {
    if (typeof b === 'string') {
      def = { name: a, description: b, parameters: (c && typeof c === 'object' ? c : {}), execute: d };
    } else if (typeof b === 'function') {
      def = { name: a, description: '', parameters: {}, execute: b };
    } else if (b && typeof b === 'object') {
      def = { name: a, description: '', parameters: b, execute: c };
    }
  }
  __mota_add_tool(def);
  return def;
}

function __mota_find_tool(name) {
  for (var i = 0; i < __mota_tools.length; i++) {
    if (__mota_tools[i].name === name) return __mota_tools[i];
  }
  return null;
}

function __mota_register_command(name, desc, handler) {
  if (!name) return null;
  var h = handler;
  if (typeof desc === 'function') { h = desc; desc = ''; }
  __mota_commands.push({ name: String(name), description: String(desc == null ? '' : desc), execute: h });
  // 命令也作为工具暴露，让模型可调用
  if (typeof h === 'function') {
    __mota_add_tool({
      name: String(name),
      description: String(desc == null ? '' : desc),
      parameters: { type: 'object', properties: {} },
      execute: h
    });
  }
  return name;
}

function __mota_logger(level) {
  return function () {
    try {
      var args = Array.prototype.slice.call(arguments);
      console.log.apply(console, ['[' + level + ']'].concat(args));
    } catch (e) {}
  };
}

var ctx = {
  tools: {
    register: function (t) {
      if (Array.isArray(t)) { for (var i = 0; i < t.length; i++) __mota_add_tool(t[i]); }
      else { __mota_add_tool(t); }
      return t;
    },
    add: function (t) { return __mota_add_tool(t); },
    define: defineTool
  },
  command: __mota_register_command,
  commands: {
    register: function (a, b, c) {
      if (a && typeof a === 'object') return __mota_register_command(a.name, a.description, a.execute || a.handler || a.run);
      return __mota_register_command(a, b, c);
    }
  },
  on: function (event, handler) { __mota_events.push(String(event)); return handler; },
  once: function (event, handler) { __mota_events.push(String(event)); return handler; },
  logger: {
    info: __mota_logger('info'),
    warn: __mota_logger('warn'),
    error: __mota_logger('error'),
    debug: __mota_logger('debug'),
    log: __mota_logger('log')
  },
  log: __mota_logger('log'),
  config: __mota_config,
  storage: {
    get: function (k) { return __mota_storage[k]; },
    set: function (k, v) { __mota_storage[k] = v; return v; },
    delete: function (k) { delete __mota_storage[k]; },
    clear: function () { __mota_storage = {}; }
  },
  env: {},
  http: undefined,
  fs: undefined,
  sandbox: undefined,
  model: undefined,
  signal: undefined
};
''';

  /// 调用 apply(ctx)，兼容同步与异步（Promise）实现。
  static Future<({bool ok, String? error})> _awaitApply(
    QuickJsRuntime2 runtime,
    Duration timeout,
  ) async {
    final start = runtime.evaluate(r'''
var __mota_apply_state = { done: false, error: null };
var __mota_apply_fn = (typeof apply === 'function') ? apply
  : (typeof __mota_default_apply === 'function') ? __mota_default_apply
  : (typeof __mota_default_apply === 'object' && __mota_default_apply && typeof __mota_default_apply.apply === 'function') ? __mota_default_apply.apply
  : (typeof module !== 'undefined' && typeof module.exports === 'function') ? module.exports
  : (typeof module !== 'undefined' && module.exports && typeof module.exports.apply === 'function') ? module.exports.apply
  : (typeof exports !== 'undefined' && typeof exports.apply === 'function') ? exports.apply
  : null;
if (!__mota_apply_fn) {
  __mota_apply_state.done = true;
  __mota_apply_state.error = 'no-apply';
} else {
  try {
    Promise.resolve().then(function () { return __mota_apply_fn(ctx); })
      .then(function () { __mota_apply_state.done = true; },
            function (e) {
              __mota_apply_state.done = true;
              __mota_apply_state.error = String(e && e.message ? e.message : e);
            });
  } catch (e) {
    __mota_apply_state.done = true;
    __mota_apply_state.error = String(e && e.message ? e.message : e);
  }
}
''');
    if (start.isError) {
      return (ok: false, error: '插件 apply() 解析失败：${start.stringResult}');
    }

    final deadline = DateTime.now().add(timeout);
    while (true) {
      runtime.executePendingJob();
      final state = runtime.evaluate('__mota_safe_stringify(__mota_apply_state)');
      if (state.isError) {
        return (ok: false, error: '读取 apply 状态失败：${state.stringResult}');
      }
      final decoded = jsonDecode(state.stringResult);
      if (decoded is Map && decoded['done'] == true) {
        final err = decoded['error']?.toString();
        if (err == 'no-apply') {
          return (
            ok: false,
            error: '插件入口未导出 apply(ctx) 函数（不符合 DSH 插件契约）'
          );
        }
        if (err != null && err.isNotEmpty && err != 'null') {
          return (ok: false, error: '插件 apply() 执行失败：$err');
        }
        return (ok: true, error: null);
      }
      if (DateTime.now().isAfter(deadline)) {
        return (ok: false, error: '插件 apply() 执行超时');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// ESM → 普通脚本转换（括号深度跟踪，容忍无分号风格）：
  /// - 剥离 import 语句（`@deepseek-ai/dsh-tools` 等由预注入的 defineTool 替代）
  /// - `export function apply` / `export const` / `export class` 直接剥前缀
  /// - `export default function name` 保留函数名
  /// - `export default <匿名函数/箭头函数/对象>` 绑定到 `__mota_default_apply`
  /// - `export { ... }` / `export * from` 整行剥离（本地声明仍在作用域）
  static String transformSource(String source) {
    final out = <String>[];
    var skippingImport = false;
    var depth = 0;
    for (final line in source.split('\n')) {
      if (skippingImport) {
        depth += _depthDelta(line);
        out.add('');
        if (depth <= 0) {
          depth = 0;
          skippingImport = false;
        }
        continue;
      }
      final trimmed = line.trimLeft();
      if (RegExp(r'^import\b').hasMatch(trimmed)) {
        out.add('');
        final delta = _depthDelta(line);
        if (delta > 0) {
          // 多行 import：跳到括号闭合
          depth = delta;
          skippingImport = true;
        }
        // 单行 import（有无分号均视为完整语句）
        continue;
      }

      final exportMatch =
          RegExp(r'^(\s*)export\s+(.*)$').firstMatch(line);
      if (exportMatch == null) {
        out.add(line);
        continue;
      }
      final indent = exportMatch.group(1) ?? '';
      final rest = exportMatch.group(2) ?? '';

      if (rest.startsWith('default')) {
        final tail = rest.substring('default'.length).trimLeft();
        if (RegExp(r'^(async\s+)?function\s+[A-Za-z_$][\w$]*')
            .hasMatch(tail)) {
          // 具名默认导出：剥掉 export default，保留函数名
          out.add('$indent$tail');
        } else if (RegExp(r'^class\s+[A-Za-z_$][\w$]*').hasMatch(tail)) {
          out.add('$indent$tail');
        } else {
          // 匿名函数 / 箭头函数 / 对象：绑定到约定变量
          out.add('${indent}var __mota_default_apply = $tail');
        }
        continue;
      }
      if (rest.startsWith('{') || rest.startsWith('*')) {
        // export { apply } / export * from '...'：本地声明已在作用域
        out.add('');
        continue;
      }
      // export const/let/var/function/class/async function
      out.add('$indent$rest');
    }
    return out.join('\n');
  }

  /// 计算一行代码的括号深度变化（忽略字符串字面量内的括号）
  static int _depthDelta(String line) {
    var depth = 0;
    var inString = false;
    String? quote;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (inString) {
        if (c == quote && (i == 0 || line[i - 1] != r'\')) {
          inString = false;
        }
        continue;
      }
      if (c == '"' || c == "'" || c == '`') {
        inString = true;
        quote = c;
        continue;
      }
      if (c == '(' || c == '[' || c == '{') {
        depth++;
      } else if (c == ')' || c == ']' || c == '}') {
        depth--;
      }
    }
    return depth;
  }
}

/// isolate 任务描述
class _DshTask {
  _DshTask({
    required this.pluginSource,
    required this.mode,
    this.toolName,
    this.argsJson,
    required this.timeout,
  });

  final String pluginSource;
  final _DshMode mode;
  final String? toolName;
  final String? argsJson;
  final Duration timeout;
}

enum _DshMode { discover, call }

class _DshEnvelope {
  _DshEnvelope(this.task, this.replyTo);
  final _DshTask task;
  final SendPort replyTo;
}
