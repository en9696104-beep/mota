import 'package:flutter_test/flutter_test.dart';
import 'package:mota/services/dsh/dsh_manifest.dart';
import 'package:mota/services/dsh/dsh_models.dart';
import 'package:mota/services/dsh/dsh_runtime.dart';
import 'dart:io';

/// DSH 插件兼容层测试：清单解析 + ESM 转换 + QuickJS 真实加载/调用
void main() {
  group('DshManifestParser', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('dsh_test_');
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    /// 写一个最小可用插件包
    void writePlugin({
      String patch = '''
insert:
  - id: hello
    name: './index.js'
''',
      String? pkg,
    }) {
      File('${tempDir.path}/package.json').writeAsStringSync(
        pkg ??
            '''
{
  "name": "dsh-hello-plugin",
  "version": "0.1.0",
  "type": "module",
  "main": "index.js",
  "dsh": { "bundle": { "patch": "./cordis.patch.yml" } }
}
''',
      );
      File('${tempDir.path}/cordis.patch.yml').writeAsStringSync(patch);
      File('${tempDir.path}/index.js').writeAsStringSync('export function apply(ctx) {}');
    }

    test('解析标准插件包：id / 包名 / 入口', () {
      writePlugin();
      final manifest = DshManifestParser.parse(tempDir.path);
      expect(manifest.pluginId, 'hello');
      expect(manifest.packageName, 'dsh-hello-plugin');
      expect(manifest.version, '0.1.0');
      expect(File(manifest.entryFile).existsSync(), isTrue);
      expect(manifest.entryFile.endsWith('index.js'), isTrue);
    });

    test('缺少 dsh.bundle.patch 时明确拒绝', () {
      writePlugin(pkg: '{"name": "x", "version": "1.0.0", "main": "index.js"}');
      File('${tempDir.path}/cordis.patch.yml').writeAsStringSync('insert:\n  - id: x\n    name: "./index.js"\n');
      expect(
        () => DshManifestParser.parse(tempDir.path),
        throwsA(isA<DshPluginException>().having(
          (e) => e.message, 'message', contains('dsh.bundle.patch'),
        )),
      );
    });

    test('补丁文件缺 insert 条目时报错', () {
      writePlugin(patch: '# empty\n');
      expect(
        () => DshManifestParser.parse(tempDir.path),
        throwsA(isA<DshPluginException>()),
      );
    });

    test('容忍引号与多余键', () {
      writePlugin(patch: '''
insert:
  - id: "hello"
    name: './index.js'
    config:
      foo: bar
''');
      final manifest = DshManifestParser.parse(tempDir.path);
      expect(manifest.pluginId, 'hello');
    });
  });

  group('DshRuntime.transformSource', () {
    test('剥离 import 与 export 前缀', () {
      const source = '''
import { defineTool } from '@deepseek-ai/dsh-tools'
import { readFileSync } from 'fs';

export const name = 'demo'
export function apply(ctx) {
  return 1;
}
''';
      final out = DshRuntime.transformSource(source);
      expect(out.contains('import'), isFalse);
      expect(out.contains('export'), isFalse);
      expect(out.contains('function apply(ctx)'), isTrue);
      expect(out.contains('const name'), isTrue);
    });

    test('多行 import 不吞后续代码', () {
      const source = '''
import {
  a,
  b
} from 'pkg';
const keep = 123;
''';
      final out = DshRuntime.transformSource(source);
      expect(out.contains('const keep = 123;'), isTrue);
    });

    test('不误伤含 import 前缀的普通标识符', () {
      const source = 'const imported = 1;\nconst importantVar = 2;\n';
      final out = DshRuntime.transformSource(source);
      expect(out, contains('const imported = 1;'));
      expect(out, contains('const importantVar = 2;'));
    });
  });

  group('DshRuntime（QuickJS 实际执行）', () {
    // 测试环境需要 flutter_js 的 Linux 原生库：
    //   LD_LIBRARY_PATH=<flutter_js 包>/linux/shared flutter test
    // 库缺失时跳过本组（真实设备 / 桌面构建环境始终可用）
    Future<bool> quickJsReady() async {
      try {
        await DshRuntime.instance
            .discoverTools('export function apply(ctx) {}');
        return true;
      } catch (_) {
        return false;
      }
    }

    const samplePlugin = '''
import { defineTool } from '@deepseek-ai/dsh-tools'

export const name = 'sample'

function buildGreeting(args) {
  return { message: 'Hello, ' + args.who + '!', plugin: 'sample' };
}

export function apply(ctx) {
  ctx.tools.register({
    name: 'kit_greet',
    description: 'Greet someone by name.',
    parameters: {
      type: 'object',
      properties: { who: { type: 'string' } },
      required: ['who']
    },
    execute: function(args) { return buildGreeting(args); }
  });

  ctx.tools.register(defineTool({
    name: 'kit_async_add',
    description: 'Async add two numbers.',
    parameters: { type: 'object', properties: { a: { type: 'number' }, b: { type: 'number' } } },
    execute: async function(args) {
      await new Promise(function(resolve) { setTimeout(resolve, 5); });
      return { sum: args.a + args.b };
    }
  }));
}
''';

    test('发现工具清单', () async {
      if (!await quickJsReady()) return;
      

      final tools = await DshRuntime.instance.discoverTools(samplePlugin);
      expect(tools.map((t) => t.name), containsAll(['kit_greet', 'kit_async_add']));
      expect(tools.firstWhere((t) => t.name == 'kit_greet').description,
          contains('Greet'));
    });

    test('同步工具执行', () async {
      if (!await quickJsReady()) return;
      

      final result = await DshRuntime.instance.callTool(
        pluginSource: samplePlugin,
        toolName: 'kit_greet',
        arguments: {'who': 'MOTA'},
      );
      expect(result.ok, isTrue);
      final value = result.value!;
      expect(value, contains('Hello, MOTA!'));
      expect(value, contains('plugin'));
    });

    test('异步（Promise）工具执行', () async {
      if (!await quickJsReady()) return;
      

      final result = await DshRuntime.instance.callTool(
        pluginSource: samplePlugin,
        toolName: 'kit_async_add',
        arguments: {'a': 2, 'b': 40},
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(result.value, contains('"sum":42'));
    });

    test('调用未注册工具返回明确错误', () async {
      if (!await quickJsReady()) return;
      

      final result = await DshRuntime.instance.callTool(
        pluginSource: samplePlugin,
        toolName: 'not_exist',
        arguments: {},
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('工具未注册'));
    });

    test('无 apply 导出的插件报契约错误', () async {
      if (!await quickJsReady()) return;
      

      expect(
        () => DshRuntime.instance.discoverTools('var x = 1;'),
        throwsA(isA<DshPluginException>().having(
          (e) => e.message, 'message', contains('apply'),
        )),
      );
    });
  });

  group('DSH 清单兼容增强', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('dsh_manifest_'));
    tearDown(() => dir.deleteSync(recursive: true));

    void writePkg(String pkg) =>
        File('${dir.path}/package.json').writeAsStringSync(pkg);
    void writeFile(String name, String content) {
      final file = File('${dir.path}/$name');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test('多 insert 条目全部解析并去重入口', () {
      writePkg(
        '{"name":"multi","version":"1.0.0","dsh":{"bundle":{"patch":"./cordis.patch.yml"}}}',
      );
      writeFile('cordis.patch.yml', '''
insert:
  - id: a
    name: './a.js'
  - id: b
    name: './b.js'
  - id: c
    name: './a.js'
''');
      writeFile('a.js', 'export function apply(ctx){}');
      writeFile('b.js', 'export function apply(ctx){}');
      final manifest = DshManifestParser.parse(dir.path);
      expect(manifest.inserts.map((e) => e.id), containsAll(['a', 'b']));
      expect(manifest.entryFiles.length, 2, reason: 'c 与 a 同入口应去重');
      expect(manifest.pluginId, 'a');
    });

    test('flow 样式与 - insert 包装', () {
      writePkg(
        '{"name":"flow","version":"1.0.0","dsh":{"bundle":{"patch":"./cordis.patch.yml"}}}',
      );
      writeFile('cordis.patch.yml', '''
insert:
  - { id: flowone, name: './one.js' }
  - insert: id: wrapped
    name: './two.js'
''');
      writeFile('one.js', 'export function apply(ctx){}');
      writeFile('two.js', 'export function apply(ctx){}');
      final manifest = DshManifestParser.parse(dir.path);
      expect(manifest.inserts.map((e) => e.id), containsAll(['flowone', 'wrapped']));
    });

    test('patch 声明为数组时合并多个补丁文件', () {
      writePkg(
        '{"name":"arr","version":"1.0.0","dsh":{"bundle":{"patch":["./a.yml","./b.yml"]}}}',
      );
      writeFile('a.yml', 'insert:\n  - id: aa\n    name: "./aa.js"\n');
      writeFile('b.yml', 'insert:\n  - id: bb\n    name: "./bb.js"\n');
      writeFile('aa.js', 'export function apply(ctx){}');
      writeFile('bb.js', 'export function apply(ctx){}');
      final manifest = DshManifestParser.parse(dir.path);
      expect(manifest.inserts.map((e) => e.id), containsAll(['aa', 'bb']));
    });

    test('裸说明符入口优先使用 package.json exports', () {
      writePkg('''
{
  "name": "exp",
  "version": "1.0.0",
  "type": "module",
  "exports": { ".": { "import": "./dist/main.mjs" } },
  "dsh": { "bundle": { "patch": "./cordis.patch.yml" } }
}
''');
      writeFile('cordis.patch.yml', 'insert:\n  - id: exp\n    name: "exp"\n');
      writeFile('dist/main.mjs', 'export function apply(ctx){}');
      final manifest = DshManifestParser.parse(dir.path);
      expect(manifest.entryFile.endsWith('main.mjs'), isTrue);
    });

    test('未声明路径时回退约定补丁文件名', () {
      writePkg(
        '{"name":"fallback","version":"1.0.0","dsh":{"bundle":{"patch":"./missing.yml"}}}',
      );
      writeFile('cordis.yml', 'insert:\n  - id: fb\n    name: "./index.js"\n');
      writeFile('index.js', 'export function apply(ctx){}');
      final manifest = DshManifestParser.parse(dir.path);
      expect(manifest.pluginId, 'fb');
    });
  });

  group('DSH ESM 转换兼容增强', () {
    test('export default 具名函数保留函数名', () {
      final out = DshRuntime.transformSource(
        'export default function apply(ctx) {\n return 1;\n}',
      );
      expect(out, contains('function apply(ctx)'));
      expect(out, isNot(contains('export')));
    });

    test('export default 匿名函数 / 箭头函数绑定默认变量', () {
      final anonymous = DshRuntime.transformSource(
        'export default function (ctx) { return 1; }',
      );
      expect(anonymous, contains('var __mota_default_apply = function (ctx)'));

      final arrow = DshRuntime.transformSource(
        'export default (ctx) => { return 1; };',
      );
      expect(arrow, contains('var __mota_default_apply = (ctx) =>'));
    });

    test('export default 对象与 export 列表剥离', () {
      final object = DshRuntime.transformSource(
        'export default { apply: function(ctx){} };',
      );
      expect(object, contains('var __mota_default_apply = { apply:'));

      final list = DshRuntime.transformSource(
        'export function apply(ctx){}\nexport { apply };',
      );
      expect(list, contains('function apply(ctx)'));
      expect(list, isNot(contains('export')));
    });

    test('export * from 整行剥离', () {
      final out = DshRuntime.transformSource(
        "export * from './other.js';\nconst keep = 1;",
      );
      expect(out, isNot(contains('export')));
      expect(out, contains('const keep = 1;'));
    });
  });

  group('DSH QuickJS 兼容增强', () {
    Future<bool> quickJsReady() async {
      try {
        await DshRuntime.instance.discoverTools('export function apply(ctx) {}');
        return true;
      } catch (_) {
        return false;
      }
    }

    test('异步 apply 注册的工具可被发现', () async {
      if (!await quickJsReady()) return;
      const source = '''
export async function apply(ctx) {
  await new Promise(function (r) { setTimeout(r, 5); });
  ctx.tools.register({
    name: 'late_tool',
    description: 'registered after await',
    execute: function () { return { ok: true }; }
  });
}
''';
      final tools = await DshRuntime.instance.discoverTools(source);
      expect(tools.map((t) => t.name), contains('late_tool'));
    });

    test('defineTool 位置参数与 inputSchema / handler 别名', () async {
      if (!await quickJsReady()) return;
      const source = '''
export function apply(ctx) {
  defineTool('pos_tool', 'positional form', {
    type: 'object', properties: { x: { type: 'string' } }
  }, function (args) { return args.x; });
  defineTool({
    name: 'schema_tool',
    description: 'schema alias',
    inputSchema: { type: 'object', properties: { y: { type: 'number' } } },
    handler: function (args) { return args.y; }
  });
}
''';
      final tools = await DshRuntime.instance.discoverTools(source);
      expect(tools.map((t) => t.name), containsAll(['pos_tool', 'schema_tool']));
      final pos = tools.firstWhere((t) => t.name == 'pos_tool');
      expect(pos.parameters['type'], 'object');
      final schema = tools.firstWhere((t) => t.name == 'schema_tool');
      expect(schema.parameters['type'], 'object',
          reason: 'inputSchema 应映射到 parameters');
    });

    test('ctx.command 暴露为可调用工具', () async {
      if (!await quickJsReady()) return;
      const source = '''
export function apply(ctx) {
  ctx.command('hello_cmd', 'say hello', function (args) {
    return { said: 'hello ' + (args.who || 'world') };
  });
}
''';
      final tools = await DshRuntime.instance.discoverTools(source);
      expect(tools.map((t) => t.name), contains('hello_cmd'));
      final result = await DshRuntime.instance.callTool(
        pluginSource: source,
        toolName: 'hello_cmd',
        arguments: {'who': 'MOTA'},
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(result.value, contains('hello MOTA'));
    });

    test('CommonJS module.exports.apply 可加载', () async {
      if (!await quickJsReady()) return;
      const source = '''
module.exports = {
  apply: function (ctx) {
    ctx.tools.register({
      name: 'cjs_tool',
      description: 'commonjs',
      execute: function () { return 'cjs-ok'; }
    });
  }
};
''';
      final tools = await DshRuntime.instance.discoverTools(source);
      expect(tools.map((t) => t.name), contains('cjs_tool'));
    });

    test('export default 箭头函数可加载', () async {
      if (!await quickJsReady()) return;
      const source = '''
export default (ctx) => {
  ctx.tools.register({
    name: 'arrow_tool',
    description: 'arrow default',
    execute: () => 'arrow-ok'
  });
};
''';
      final tools = await DshRuntime.instance.discoverTools(source);
      expect(tools.map((t) => t.name), contains('arrow_tool'));
    });

    test('execute 接收第二参数 ctx', () async {
      if (!await quickJsReady()) return;
      const source = '''
export function apply(ctx) {
  ctx.tools.register({
    name: 'ctx_tool',
    description: 'uses ctx',
    execute: function (args, innerCtx) {
      innerCtx.storage.set('k', 'v');
      return innerCtx.storage.get('k');
    }
  });
}
''';
      final result = await DshRuntime.instance.callTool(
        pluginSource: source,
        toolName: 'ctx_tool',
        arguments: const {},
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(result.value, contains('v'));
    });

    test('MCP content 数组返回值提取纯文本', () async {
      if (!await quickJsReady()) return;
      const source = '''
export function apply(ctx) {
  ctx.tools.register({
    name: 'mcp_style',
    description: 'mcp content',
    execute: function () {
      return { content: [{ type: 'text', text: 'hello from mcp' }] };
    }
  });
}
''';
      final result = await DshRuntime.instance.callTool(
        pluginSource: source,
        toolName: 'mcp_style',
        arguments: const {},
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(result.feedback, contains('hello from mcp'));
      expect(result.feedback, isNot(contains('"content"')));
    });
  });
}
