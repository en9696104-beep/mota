import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../routes/app_routes.dart';
import '../services/remote/api_model_service.dart';
import '../services/remote/bmoe_backend.dart';
import '../theme/app_theme.dart';

/// BMOE（BigMoeOnEdge）专家卸载后端配置分区。
///
/// 用户在电脑上启动 bmoe-server 后，在这里选择专家卸载模式、生成启动命令、
/// 测试连通性，并把服务添加为一个可对话的 API 后端（走 OpenAI 兼容协议）。
class BmoeSection extends StatefulWidget {
  const BmoeSection({super.key});

  @override
  State<BmoeSection> createState() => _BmoeSectionState();
}

class _BmoeSectionState extends State<BmoeSection> {
  BmoeOffloadMode _mode = BmoeOffloadMode.auto;
  final _name = TextEditingController();
  final _ggufPath = TextEditingController();
  final _host = TextEditingController(text: '127.0.0.1');
  final _port = TextEditingController(text: '${BmoeBackend.defaultPort}');
  final _context = TextEditingController(text: '${BmoeBackend.defaultContext}');
  final _apiKey = TextEditingController();
  bool _allowLan = false;
  bool _probing = false;
  bool _saving = false;
  BmoeProbeResult? _probeResult;

  int get _portNum =>
      int.tryParse(_port.text.trim()) ?? BmoeBackend.defaultPort;
  int get _contextNum =>
      int.tryParse(_context.text.trim()) ?? BmoeBackend.defaultContext;

  String get _baseUrl => BmoeBackend.baseUrlFor(_host.text, _portNum);

  String get _command => BmoeBackend.buildCommand(
        ggufPath: _ggufPath.text,
        mode: _mode,
        contextSize: _contextNum,
        port: _portNum,
        allowLan: _allowLan,
        apiKey: _apiKey.text,
      );

  Future<void> _openProject() async {
    final uri = Uri.parse(BmoeBackend.projectUrl);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      Get.snackbar('打开失败', '未找到可处理该链接的应用');
    }
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    Get.snackbar('已复制', '$label 已复制到剪贴板');
  }

  Future<void> _probe() async {
    if (_probing) return;
    setState(() {
      _probing = true;
      _probeResult = null;
    });
    final result = await BmoeBackend.probe(_baseUrl, apiKey: _apiKey.text.trim());
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probeResult = result;
    });
  }

  Future<void> _save() async {
    if (_ggufPath.text.trim().isEmpty) {
      Get.snackbar('缺少模型路径', '请填写电脑上 GGUF 模型的绝对路径');
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    final service = ApiModelService.to;
    await service.add(
      name: _name.text.trim().isEmpty
          ? 'BMOE · ${_mode.label}'
          : _name.text.trim(),
      baseUrl: _baseUrl,
      apiKey: _apiKey.text.trim(),
      model: BmoeBackend.placeholderModel,
      kind: 'bmoe',
      offloadMode: _mode.name,
      ggufPath: _ggufPath.text.trim(),
      contextSize: _contextNum,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    Get.snackbar('已添加', 'BMOE 后端已加入「API 模型」，可直接对话');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 说明 + 署名
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '通过 BigMoeOnEdge 运行超过内存大小的 MoE 模型：专家按需从磁盘流式加载，'
                'MOTA 以 OpenAI 兼容协议连接你电脑上运行的 bmoe-server。',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              SizedBox(height: 6),
              Text(
                '引擎：${BmoeBackend.attribution}（MOTA 仅通过 HTTP API 接入，未复制其源码）',
                style: TextStyle(
                  color: AppColors.textTertiary,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),

        // 安装引导
        _OutlinedTile(
          icon: Icons.download_outlined,
          title: '① 安装 bmoe-server',
          subtitle: '在电脑终端运行；也可下载桌面 App（内置服务）',
          onTap: () => _copy(BmoeBackend.installCommand, '安装命令'),
          trailingIcon: Icons.copy_all_outlined,
        ),
        const SizedBox(height: 6),
        _MiniLink(text: '打开 BigMoeOnEdge 项目主页', onTap: _openProject),
        const SizedBox(height: 6),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: SelectableText(
            BmoeBackend.installCommand,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 10.5,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(height: AppSpace.lg),

        // 模式选择
        const _SectionLabel('② 选择专家卸载模式'),
        const SizedBox(height: 6),
        for (final mode in BmoeOffloadMode.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _ModeCard(
              mode: mode,
              selected: _mode == mode,
              onTap: () => setState(() => _mode = mode),
            ),
          ),
        const SizedBox(height: AppSpace.lg),

        // 连接参数
        const _SectionLabel('③ 填写服务端参数'),
        const SizedBox(height: 6),
        _field(_name, '名称（可留空，自动生成）'),
        _field(
          _ggufPath,
          'GGUF 模型绝对路径（如 /models/Qwen3-30B-A3B-Q4_K_M.gguf）',
        ),
        Row(
          children: [
            Expanded(child: _field(_host, '主机（127.0.0.1 或电脑局域网 IP）')),
            const SizedBox(width: 10),
            SizedBox(width: 90, child: _field(_port, '端口')),
          ],
        ),
        Row(
          children: [
            Expanded(child: _field(_context, '上下文 tokens')),
            const SizedBox(width: 10),
            SizedBox(width: 120, child: _field(_apiKey, 'API Key（可选）')),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _allowLan,
          onChanged: (v) => setState(() => _allowLan = v),
          title: const Text(
            '允许手机等局域网设备连接',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5),
          ),
          subtitle: const Text(
            '开启后命令将加 --host 0.0.0.0；电脑需与手机同 Wi-Fi，并填电脑的局域网 IP',
            style: TextStyle(color: AppColors.textTertiary, fontSize: 10.5),
          ),
          activeThumbColor: AppColors.accent,
        ),
        const SizedBox(height: AppSpace.md),

        // 启动命令
        const _SectionLabel('④ 在电脑上运行此命令'),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                _command,
                style: const TextStyle(
                  color: AppColors.accent,
                  fontSize: 11,
                  fontFamily: 'monospace',
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _copy(_command, '启动命令'),
                  icon: const Icon(Icons.copy_all_outlined, size: 15),
                  label: const Text('复制命令'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),

        // 测试连接 + 保存
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _probing ? null : _probe,
                icon: _probing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_find_outlined, size: 16),
                label: Text(_probing ? '测试中…' : '测试连接'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.add_link_outlined, size: 16),
                label: Text(_saving ? '添加中…' : '添加为对话后端'),
              ),
            ),
          ],
        ),
        if (_probeResult != null) ...[
          const SizedBox(height: 10),
          _ProbeBanner(result: _probeResult!),
        ],
        const SizedBox(height: AppSpace.md),
        const _Hint(
          '提示：BMOE 忽略请求里的 model 字段，实际回答的是服务端已加载的模型；'
          '切换模型请在电脑端的 bmoe-server 重新加载。运行前请先在本机安装并启动服务。',
        ),
        const SizedBox(height: AppSpace.lg),

        // 已添加的 BMOE 后端
        const _SectionLabel('已添加的 BMOE 后端'),
        const SizedBox(height: 6),
        Obx(() {
          final configs = ApiModelService.to.configs
              .where((c) => c.isBmoe)
              .toList();
          if (configs.isEmpty) {
            return const _Hint('尚无 BMOE 后端，按上面步骤添加。');
          }
          return Column(
            children: [
              for (final config in configs) ...[
                _BmoeCard(config: config),
                const SizedBox(height: 6),
              ],
            ],
          );
        }),
      ],
    );
  }

  static Widget _field(TextEditingController controller, String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(
            color: AppColors.textTertiary,
            fontSize: 11,
          ),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          text,
          style: const TextStyle(
            color: AppColors.textTertiary,
            fontSize: 11,
            height: 1.6,
          ),
        ),
      );
}

class _OutlinedTile extends StatelessWidget {
  const _OutlinedTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.trailingIcon,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final IconData trailingIcon;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.textTertiary,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(trailingIcon, size: 17, color: AppColors.accent),
            ],
          ),
        ),
      );
}

class _MiniLink extends StatelessWidget {
  const _MiniLink({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          child: Text(
            text,
            style: const TextStyle(
              color: AppColors.accent,
              fontSize: 11,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      );
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final BmoeOffloadMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.accent : AppColors.border,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 18,
                color: selected ? AppColors.accent : AppColors.textTertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode.label,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      mode.description,
                      style: const TextStyle(
                        color: AppColors.textTertiary,
                        fontSize: 10.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _ProbeBanner extends StatelessWidget {
  const _ProbeBanner({required this.result});
  final BmoeProbeResult result;

  @override
  Widget build(BuildContext context) {
    final ok = result.reachable;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: ok ? AppColors.accentSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ok ? AppColors.accent : AppColors.danger,
        ),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.error_outline,
            size: 18,
            color: ok ? AppColors.accent : AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              result.message +
                  (result.modelId != null ? ' · 模型：${result.modelId}' : ''),
              style: TextStyle(
                color: ok ? AppColors.textPrimary : AppColors.danger,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BmoeCard extends StatelessWidget {
  const _BmoeCard({required this.config});
  final ApiModelConfig config;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.memory_outlined,
              size: 18,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  config.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${config.bmoeMode.label} · ${config.baseUrl}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => Get.toNamed(
              AppRoutes.chat,
              arguments: <String, dynamic>{
                'apiModelId': config.id,
                'modelName': config.name,
              },
            ),
            child: const Text(
              '对话',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          PopupMenuButton<String>(
            color: AppColors.surfaceHigh,
            icon: const Icon(
              Icons.more_vert,
              size: 18,
              color: AppColors.textSecondary,
            ),
            onSelected: (value) async {
              if (value == 'delete') {
                await ApiModelService.to.remove(config.id);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  '删除',
                  style: TextStyle(color: AppColors.danger, fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
