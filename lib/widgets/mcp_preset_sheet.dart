import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/mcp_controller.dart';
import '../services/mcp/mcp_presets.dart';
import '../theme/app_theme.dart';

/// 「连接外部应用」底部面板。
///
/// 对标 ChatGPT 的连接器体验：不用懂 MCP，点一个应用就能接上；
/// 需要 Key 的应用弹一个输入框；也支持整段粘贴 `mcpServers` 配置。
class McpPresetSheet extends StatefulWidget {
  const McpPresetSheet({super.key});

  static Future<void> show() {
    return Get.bottomSheet<void>(
      const McpPresetSheet(),
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
    );
  }

  @override
  State<McpPresetSheet> createState() => _McpPresetSheetState();
}

class _McpPresetSheetState extends State<McpPresetSheet> {
  final McpController _mcp = Get.find<McpController>();

  /// 正在连接的预设 id（显示转圈并禁止重复点击）
  String? _busyId;

  /// 正在导入配置
  bool _importing = false;

  bool _isConnected(McpPreset preset) {
    return _mcp.servers.any((s) => s.name == preset.name && s.connected.value);
  }

  McpServerEntry? _entryOf(McpPreset preset) {
    for (final entry in _mcp.servers.reversed) {
      if (entry.name == preset.name) return entry;
    }
    return null;
  }

  Future<void> _tapPreset(McpPreset preset) async {
    if (_busyId != null) return;
    if (_isConnected(preset)) {
      Get.snackbar(
        '已连接'.tr,
        '${preset.name} 已在应用中，可直接使用',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    var input = '';
    if (preset.needsInput) {
      final value = await _askInput(preset);
      if (value == null) return;
      if (value.trim().isEmpty) {
        Get.snackbar(
          '未填写'.tr,
          '${preset.inputLabel} 不能为空',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }
      input = value.trim();
    }
    setState(() => _busyId = preset.id);
    final ok = await _mcp.addPreset(preset, input: input);
    if (!mounted) return;
    setState(() => _busyId = null);
    final entry = _entryOf(preset);
    if (ok) {
      Get.back();
      Get.snackbar(
        '已连接 ${preset.name}',
        '发现 @n 个工具'.trParams({'n': '${entry?.tools.length ?? 0}'}),
        snackPosition: SnackPosition.BOTTOM,
      );
    } else {
      Get.snackbar(
        '连接失败'.tr,
        entry?.error.value.isNotEmpty == true
            ? entry!.error.value
            : '请检查网络与 Key 是否有效'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  /// 需要 Key / 仓库名时的输入弹窗
  Future<String?> _askInput(McpPreset preset) async {
    final controller = TextEditingController();
    var obscure = preset.secret;
    final result = await Get.dialog<String>(
      StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            preset.inputLabel ?? '填写参数'.tr,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (preset.inputHint != null)
                Text(
                  preset.inputHint!,
                  style: const TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                obscureText: obscure,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                ),
                cursorColor: AppColors.accent,
                decoration: InputDecoration(
                  hintText: preset.inputHint,
                  hintStyle: const TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 13,
                  ),
                  filled: true,
                  fillColor: AppColors.surfaceHigh,
                  suffixIcon: preset.secret
                      ? IconButton(
                          icon: Icon(
                            obscure
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 18,
                            color: AppColors.textTertiary,
                          ),
                          onPressed: () =>
                              setDialogState(() => obscure = !obscure),
                        )
                      : null,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(),
              child: Text(
                '取消'.tr,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Get.back(result: controller.text),
              child: Text('连接'.tr),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  /// 粘贴 mcpServers JSON 导入
  Future<void> _importConfig() async {
    final controller = TextEditingController();
    final raw = await Get.dialog<String>(
      AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '粘贴 MCP 配置'.tr,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '支持 Claude Desktop / Cursor / VS Code 的 mcpServers 配置，'
              '可一次导入多个 HTTP 服务器'.tr,
              style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 7,
              minLines: 5,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontFamily: 'monospace',
                height: 1.4,
              ),
              cursorColor: AppColors.accent,
              decoration: const InputDecoration(
                hintText:
                    '{\n  "mcpServers": {\n'
                    '    "deepwiki": { "url": "https://mcp.deepwiki.com/mcp" }\n'
                    '  }\n}',
                hintStyle: TextStyle(
                  color: AppColors.textTertiary,
                  fontSize: 11,
                  fontFamily: 'monospace',
                ),
                filled: true,
                fillColor: AppColors.surfaceHigh,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'stdio（command 启动本地进程）的条目无法在手机上运行，会自动跳过。'.tr,
              style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 11,
                height: 1.5,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: Text(
              '取消'.tr,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Get.back(result: controller.text),
            child: Text('导入'.tr),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    setState(() => _importing = true);
    final summary = await _mcp.importConfig(raw);
    if (!mounted) return;
    setState(() => _importing = false);
    if (summary.added.isNotEmpty) {
      Get.back();
    }
    Get.snackbar(
      summary.added.isEmpty ? '导入完成（未连接）'.tr : '导入完成'.tr,
      summary.describe(),
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 4),
    );
  }

  /// 手动填写任意 HTTP 端点
  Future<void> _manualAdd() async {
    final urlController = TextEditingController();
    final nameController = TextEditingController();
    final result = await Get.dialog<List<String>>(
      AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '手动添加服务器'.tr,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameController,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
              ),
              cursorColor: AppColors.accent,
              decoration: const InputDecoration(
                hintText: '名称（可选）',
                hintStyle: TextStyle(
                  color: AppColors.textTertiary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor: AppColors.surfaceHigh,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlController,
              autofocus: true,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
              ),
              cursorColor: AppColors.accent,
              decoration: const InputDecoration(
                hintText: 'http://192.168.1.5:3000/mcp',
                hintStyle: TextStyle(
                  color: AppColors.textTertiary,
                  fontSize: 13,
                ),
                filled: true,
                fillColor: AppColors.surfaceHigh,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: Text(
              '取消'.tr,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.black,
            ),
            onPressed: () =>
                Get.back(result: <String>[nameController.text, urlController.text]),
            child: Text('连接'.tr),
          ),
        ],
      ),
    );
    urlController.dispose();
    nameController.dispose();
    if (result == null || !mounted) return;
    final url = result[1].trim();
    if (url.isEmpty) return;
    setState(() => _importing = true);
    final ok = await _mcp.addServer(url, name: result[0].trim());
    if (!mounted) return;
    setState(() => _importing = false);
    if (ok) {
      Get.back();
      final entry = _mcp.servers.last;
      Get.snackbar(
        '连接成功'.tr,
        '发现 @n 个工具'.trParams({'n': '${entry.tools.length}'}),
        snackPosition: SnackPosition.BOTTOM,
      );
    } else {
      final entry = _mcp.servers.last;
      Get.snackbar(
        '连接失败'.tr,
        entry.error.value.isNotEmpty ? entry.error.value : '请检查地址与网络'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    return Container(
      constraints: BoxConstraints(maxHeight: height * 0.82),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                Icons.extension_rounded,
                size: 18,
                color: AppColors.accent,
              ),
              const SizedBox(width: 8),
              Text(
                '连接外部应用'.tr,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (_importing)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '一键接入常用工具服务，本地模型即可调用其能力'.tr,
            style: const TextStyle(color: AppColors.textTertiary, fontSize: 12),
          ),
          const SizedBox(height: 14),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                ...mcpPresets.map(_presetTile),
                const SizedBox(height: 4),
                Text(
                  '更多接入方式'.tr,
                  style: const TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                _actionTile(
                  icon: Icons.content_paste_rounded,
                  title: '粘贴 mcpServers 配置'.tr,
                  subtitle: '从 Claude Desktop / Cursor / VS Code 复制过来',
                  onTap: _importing ? null : _importConfig,
                ),
                _actionTile(
                  icon: Icons.link_rounded,
                  title: '手动输入地址'.tr,
                  subtitle: '局域网自建或任意 Streamable HTTP 端点',
                  onTap: _importing ? null : _manualAdd,
                ),
                const SizedBox(height: 10),
                Text(
                  '需要浏览器 OAuth 授权的应用（如 Notion、Linear）暂不支持。'.tr,
                  style: const TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _presetTile(McpPreset preset) {
    final connected = _isConnected(preset);
    final busy = _busyId == preset.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: busy ? null : () => _tapPreset(preset),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: connected ? AppColors.accent : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  preset.name.substring(0, 1).toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            preset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (preset.needsInput) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '需 Key'.tr,
                              style: const TextStyle(
                                color: AppColors.textTertiary,
                                fontSize: 9.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                )
              else if (connected)
                const Icon(Icons.check_circle, size: 18, color: AppColors.accent)
              else
                const Icon(
                  Icons.add_circle_outline,
                  size: 18,
                  color: AppColors.textTertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
