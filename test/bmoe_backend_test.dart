import 'package:flutter_test/flutter_test.dart';
import 'package:mota/services/remote/api_model_service.dart';
import 'package:mota/services/remote/bmoe_backend.dart';

void main() {
  group('BmoeOffloadMode 模式契约', () {
    test('4 种模式齐全且各有中文标签/说明', () {
      expect(BmoeOffloadMode.values.length, 4);
      for (final mode in BmoeOffloadMode.values) {
        expect(mode.label, isNotEmpty, reason: '$mode 缺少标签');
        expect(mode.description, isNotEmpty, reason: '$mode 缺少说明');
        expect(mode.cliFlags, isNotEmpty, reason: '$mode 缺少启动参数');
      }
    });

    test('每种模式的启动参数与官方文档一致', () {
      expect(BmoeOffloadMode.auto.cliFlags, contains('--auto'));
      expect(
        BmoeOffloadMode.streamRam.cliFlags,
        containsAll(<String>['--moe-stream', '--cache-mb', 'auto']),
      );
      expect(
        BmoeOffloadMode.streamDevice.cliFlags,
        containsAll(<String>['--moe-stream', '--device-cache-mb', 'auto']),
      );
      expect(
        BmoeOffloadMode.mmap.cliFlags,
        contains('--no-moe-stream'),
      );
    });

    test('流式标志与模式语义一致', () {
      expect(BmoeOffloadMode.auto.isStreaming, isTrue);
      expect(BmoeOffloadMode.streamRam.isStreaming, isTrue);
      expect(BmoeOffloadMode.streamDevice.isStreaming, isTrue);
      expect(BmoeOffloadMode.mmap.isStreaming, isFalse);
    });

    test('fromName 还原且非法值回退 auto', () {
      expect(
        BmoeOffloadMode.fromName('streamRam'),
        BmoeOffloadMode.streamRam,
      );
      expect(BmoeOffloadMode.fromName('not-exist'), BmoeOffloadMode.auto);
      expect(BmoeOffloadMode.fromName(null), BmoeOffloadMode.auto);
    });
  });

  group('BmoeBackend 命令生成', () {
    const path = '/models/Qwen3-30B-A3B-Q4_K_M.gguf';

    test('自动模式命令含端口/上下文/模型/--auto', () {
      final cmd = BmoeBackend.buildCommand(
        ggufPath: path,
        mode: BmoeOffloadMode.auto,
      );
      expect(cmd, startsWith('bmoe-server'));
      expect(cmd, contains('-m $path'));
      expect(cmd, contains('-c ${BmoeBackend.defaultContext}'));
      expect(cmd, contains('--port ${BmoeBackend.defaultPort}'));
      expect(cmd, contains('--auto'));
    });

    test('内存流式模式含 cache-mb auto', () {
      final cmd = BmoeBackend.buildCommand(
        ggufPath: path,
        mode: BmoeOffloadMode.streamRam,
        contextSize: 65536,
      );
      expect(cmd, contains('-c 65536'));
      expect(cmd, contains('--moe-stream --cache-mb auto'));
      expect(cmd, isNot(contains('--device-cache-mb')));
    });

    test('显卡流式模式含 device-cache-mb auto', () {
      final cmd = BmoeBackend.buildCommand(
        ggufPath: path,
        mode: BmoeOffloadMode.streamDevice,
      );
      expect(cmd, contains('--moe-stream --device-cache-mb auto'));
    });

    test('关闭卸载模式含 --no-moe-stream', () {
      final cmd = BmoeBackend.buildCommand(
        ggufPath: path,
        mode: BmoeOffloadMode.mmap,
      );
      expect(cmd, contains('--no-moe-stream'));
      expect(cmd, isNot(contains('--auto')));
    });

    test('含空格的路径加引号', () {
      final cmd = BmoeBackend.buildCommand(
        ggufPath: '/models/my model.gguf',
        mode: BmoeOffloadMode.auto,
      );
      expect(cmd, contains('"/models/my model.gguf"'));
    });

    test('局域网模式加 host，设置 key 时不回显真实密钥', () {
      final withKey = BmoeBackend.buildCommand(
        ggufPath: path,
        mode: BmoeOffloadMode.auto,
        allowLan: true,
        apiKey: 'super-secret-key',
      );
      expect(withKey, contains('--host 0.0.0.0'));
      expect(withKey, contains('--api-key'));
      expect(withKey, isNot(contains('super-secret-key')));

      final noKey = BmoeBackend.buildCommand(
        ggufPath: path,
        mode: BmoeOffloadMode.auto,
        allowLan: true,
      );
      expect(noKey, contains('--no-api-key'));
    });

    test('空路径给占位符，不留空 -m', () {
      final cmd = BmoeBackend.buildCommand(
        ggufPath: '',
        mode: BmoeOffloadMode.auto,
      );
      expect(cmd, contains('-m <模型.gguf 路径>'));
    });
  });

  group('BmoeBackend 地址推导', () {
    test('默认主机与端口', () {
      expect(
        BmoeBackend.baseUrlFor('127.0.0.1', 8765),
        'http://127.0.0.1:8765/v1',
      );
    });

    test('裸 IP 自动补 http 与端口', () {
      expect(
        BmoeBackend.baseUrlFor('192.168.1.5', 9000),
        'http://192.168.1.5:9000/v1',
      );
    });

    test('已带 scheme 不重复添加', () {
      expect(
        BmoeBackend.baseUrlFor('http://192.168.1.5', 8765),
        'http://192.168.1.5:8765/v1',
      );
    });

    test('health URL 从各种 baseUrl 推导且无需 key', () {
      expect(
        BmoeBackend.healthUrl('http://127.0.0.1:8765/v1'),
        'http://127.0.0.1:8765/health',
      );
      expect(
        BmoeBackend.healthUrl('http://192.168.1.5:8765/v1/chat/completions'),
        'http://192.168.1.5:8765/health',
      );
      expect(BmoeBackend.healthUrl('not a url'), '');
    });

    test('常量契约：端口/上下文/占位模型/署名', () {
      expect(BmoeBackend.defaultPort, 8765);
      expect(BmoeBackend.defaultContext, greaterThanOrEqualTo(32768));
      expect(BmoeBackend.placeholderModel, 'local');
      expect(BmoeBackend.attribution, contains('Apache-2.0'));
      expect(BmoeBackend.installCommand, contains('BigMoeOnEdge'));
    });
  });

  group('BMOE 后端作为 API 模型（向后兼容）', () {
    test('新增字段 toJson/fromJson 往返', () {
      final config = ApiModelConfig(
        id: 'bmoe1',
        name: 'BMOE · 自动规划',
        baseUrl: 'http://127.0.0.1:8765/v1',
        apiKey: '',
        model: 'local',
        kind: 'bmoe',
        offloadMode: 'streamRam',
        ggufPath: '/models/qwen.gguf',
        contextSize: 65536,
      );
      final restored = ApiModelConfig.fromJson(config.toJson());
      expect(restored.isBmoe, isTrue);
      expect(restored.bmoeMode, BmoeOffloadMode.streamRam);
      expect(restored.ggufPath, '/models/qwen.gguf');
      expect(restored.contextSize, 65536);
    });

    test('旧数据（无新字段）默认普通 API 模型', () {
      final legacy = ApiModelConfig.fromJson(<String, dynamic>{
        'id': 'old',
        'name': 'DeepSeek',
        'baseUrl': 'https://api.deepseek.com',
        'apiKey': 'sk-x',
        'model': 'deepseek-chat',
      });
      expect(legacy.kind, 'api');
      expect(legacy.isBmoe, isFalse);
      expect(legacy.contextSize, 0);
      expect(legacy.bmoeMode, BmoeOffloadMode.auto);
    });

    test('非法 offloadMode 回退 auto', () {
      final config = ApiModelConfig(
        id: 'x',
        name: 'n',
        baseUrl: 'http://x',
        apiKey: '',
        model: 'local',
        kind: 'bmoe',
        offloadMode: 'bogus',
      );
      expect(config.bmoeMode, BmoeOffloadMode.auto);
    });
  });
}
