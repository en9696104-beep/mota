import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mota/controllers/mcp_controller.dart';
import 'package:mota/services/mcp/mcp_config_parser.dart';
import 'package:mota/services/mcp/mcp_presets.dart';

void main() {
  group('presets', () {
    test('id 唯一且端点均为 https', () {
      final ids = mcpPresets.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final preset in mcpPresets) {
        expect(preset.endpoint.startsWith('https://'), isTrue,
            reason: '${preset.name} 端点不是 https');
      }
    });

    test('免 Key 预设在无输入时端点原样可用', () {
      final deepwiki = mcpPresetById('deepwiki')!;
      expect(deepwiki.needsInput, isFalse);
      expect(deepwiki.resolveUrl(), 'https://mcp.deepwiki.com/mcp');
      expect(deepwiki.resolveHeaders(), isEmpty);
    });

    test('URL 模板参数会被 URL 编码后替换', () {
      final gitmcp = mcpPresetById('gitmcp')!;
      expect(
        gitmcp.resolveUrl('flutter/flutter'),
        'https://gitmcp.io/flutter%2Fflutter',
      );
      final exa = mcpPresetById('exa')!;
      expect(
        exa.resolveUrl('abc 123'),
        contains('exaApiKey=abc%20123'),
      );
    });

    test('请求头类预设拼出 Bearer 头', () {
      final github = mcpPresetById('github')!;
      expect(github.resolveHeaders('ghp_x'), <String, String>{
        'Authorization': 'Bearer ghp_x',
      });
      // 未填 Key 时不产生空头
      expect(github.resolveHeaders(''), isEmpty);
    });
  });

  group('parseMcpServersConfig', () {
    test('标准 mcpServers 对象', () {
      final result = parseMcpServersConfig(jsonEncode(<String, dynamic>{
        'mcpServers': <String, dynamic>{
          'deepwiki': <String, dynamic>{
            'url': 'https://mcp.deepwiki.com/mcp',
          },
        },
      }));
      expect(result.entries, hasLength(1));
      expect(result.entries.single.name, 'deepwiki');
      expect(result.entries.single.url, 'https://mcp.deepwiki.com/mcp');
      expect(result.warnings, isEmpty);
    });

    test('保留自定义请求头', () {
      final result = parseMcpServersConfig(jsonEncode(<String, dynamic>{
        'mcpServers': <String, dynamic>{
          'hf': <String, dynamic>{
            'url': 'https://huggingface.co/mcp',
            'headers': <String, dynamic>{'Authorization': 'Bearer hf_x'},
          },
        },
      }));
      expect(result.entries.single.headers['Authorization'], 'Bearer hf_x');
    });

    test('剥掉 Markdown 代码围栏后解析', () {
      const raw = '```json\n'
          '{"mcpServers":{"a":{"url":"https://a.example/mcp"}}}\n'
          '```';
      final result = parseMcpServersConfig(raw);
      expect(result.entries.single.url, 'https://a.example/mcp');
    });

    test('直接以服务器名为键也认', () {
      const raw = '{"docs":{"serverUrl":"https://docs.example/mcp"}}';
      final result = parseMcpServersConfig(raw);
      expect(result.entries.single.name, 'docs');
      expect(result.entries.single.url, 'https://docs.example/mcp');
    });

    test('stdio（command）条目跳过并给出说明', () {
      final result = parseMcpServersConfig(jsonEncode(<String, dynamic>{
        'mcpServers': <String, dynamic>{
          'local': <String, dynamic>{
            'command': 'npx',
            'args': <String>['-y', 'some-mcp'],
          },
          'remote': <String, dynamic>{'url': 'https://r.example/mcp'},
        },
      }));
      expect(result.entries.map((e) => e.name), <String>['remote']);
      expect(result.warnings.single, contains('local'));
      expect(result.warnings.single, contains('stdio'));
    });

    test('非 http(s) 地址被拒绝', () {
      final result = parseMcpServersConfig(jsonEncode(<String, dynamic>{
        'mcpServers': <String, dynamic>{
          'bad': <String, dynamic>{'url': 'ftp://x.example/mcp'},
        },
      }));
      expect(result.entries, isEmpty);
      expect(result.warnings.single, contains('http'));
    });

    test('VS Code 风格 servers 数组', () {
      final result = parseMcpServersConfig(jsonEncode(<String, dynamic>{
        'servers': <dynamic>[
          <String, dynamic>{
            'name': 'cf',
            'url': 'https://docs.mcp.cloudflare.com/mcp',
          },
        ],
      }));
      expect(result.entries.single.name, 'cf');
    });

    test('非法 JSON 与空配置走 warning 而不是抛异常', () {
      expect(parseMcpServersConfig('not json').entries, isEmpty);
      expect(parseMcpServersConfig('not json').warnings, isNotEmpty);
      expect(parseMcpServersConfig('  ').warnings.single, '配置为空');
      expect(parseMcpServersConfig('{"foo":1}').warnings, isNotEmpty);
    });
  });

  group('McpServerEntry 持久化', () {
    test('名称 / 请求头往返', () {
      final entry = McpServerEntry(
        url: 'https://api.githubcopilot.com/mcp/',
        name: 'GitHub',
        headers: const <String, String>{'Authorization': 'Bearer x'},
      );
      final restored = McpServerEntry.fromJson(
        jsonDecode(jsonEncode(entry.toJson())) as Map<String, dynamic>,
      )!;
      expect(restored.name, 'GitHub');
      expect(restored.url, entry.url);
      expect(restored.headers['Authorization'], 'Bearer x');
      expect(restored.label, 'GitHub');
    });

    test('无名称时回退主机名；缺 url 返回 null', () {
      final entry = McpServerEntry(url: 'http://192.168.1.5:3000/mcp');
      expect(entry.label, '192.168.1.5');
      expect(McpServerEntry.fromJson(<String, dynamic>{}), isNull);
      expect(
        McpServerEntry.fromJson(<String, dynamic>{'url': '  '}),
        isNull,
      );
    });
  });
}
