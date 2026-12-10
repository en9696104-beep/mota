import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/app_config.dart';
import '../routes/app_routes.dart';
import '../screens/settings_page.dart';
import '../theme/app_theme.dart';

/// Tab 5：「我的」——把设置 / 插件 / 外部应用 / 脚本 / 记忆 / API 等
/// 原本堆在设置长列表里的功能，按用途聚合为二级入口。
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('我的'.tr)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.md,
          AppSpace.lg,
          AppSpace.xl,
        ),
        children: const <Widget>[
          _ProfileHeader(),
          SizedBox(height: AppSpace.xl),
          _GroupTitle('偏好'),
          _EntryTile(
            icon: Icons.tune,
            title: '通用',
            subtitle: '界面语言与显示',
            section: SettingsSection.general,
          ),
          _EntryTile(
            icon: Icons.chat_bubble_outline,
            title: '对话',
            subtitle: 'Ask 人机问答机制',
            section: SettingsSection.chat,
          ),
          _EntryTile(
            icon: Icons.psychology_outlined,
            title: '记忆',
            subtitle: '跨对话记忆与提取模型',
            section: SettingsSection.memory,
          ),
          SizedBox(height: AppSpace.xl),
          _GroupTitle('模型与能力'),
          _EntryTile(
            icon: Icons.cloud_outlined,
            title: 'API 模型',
            subtitle: '接入 OpenAI 兼容远程模型',
            section: SettingsSection.apiModels,
          ),
          _EntryTile(
            icon: Icons.dns_outlined,
            title: '本地 API',
            subtitle: '让第三方工具调用本机算力',
            section: SettingsSection.localApi,
          ),
          _EntryTile(
            icon: Icons.memory_outlined,
            title: 'BMOE 专家卸载',
            subtitle: '运行超过内存大小的 MoE 模型',
            section: SettingsSection.bmoe,
          ),
          _EntryTile(
            icon: Icons.extension_outlined,
            title: '外部应用',
            subtitle: 'MCP 预设与配置导入',
            section: SettingsSection.mcp,
          ),
          _DshEntryTile(),
          _ScriptsEntryTile(),
          SizedBox(height: AppSpace.xl),
          _GroupTitle('系统'),
          _EntryTile(
            icon: Icons.info_outlined,
            title: '关于与更新',
            subtitle: '版本信息 · 检查更新',
            section: SettingsSection.about,
          ),
          _EntryTile(
            icon: Icons.storefront_outlined,
            title: '商店数据',
            subtitle: '数据来源与模型数量',
            section: SettingsSection.storeData,
          ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: const Icon(
              Icons.flash_on,
              size: 26,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'MOTA',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppFont.heading,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  '本地离线 AI · v@v'.trParams({'v': AppConfig.currentVersion}),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppFont.caption,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpace.xs,
        bottom: AppSpace.sm,
      ),
      child: Text(
        text.tr,
        style: const TextStyle(
          color: AppColors.textTertiary,
          fontSize: AppFont.caption,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.section,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final SettingsSection section;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: () => Get.to(() => SettingsPage(section: section)),
    );
  }
}

class _DshEntryTile extends StatelessWidget {
  const _DshEntryTile();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      icon: Icons.extension_outlined,
      title: 'DSH 插件',
      subtitle: 'DeepSeek Harness 兼容插件',
      route: AppRoutes.dshPlugins,
    );
  }
}

class _ScriptsEntryTile extends StatelessWidget {
  const _ScriptsEntryTile();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      icon: Icons.code_outlined,
      title: 'JS 脚本',
      subtitle: 'QuickJS 沙箱中编写与运行',
      route: AppRoutes.scripts,
    );
  }
}

/// 统一的入口行：图标方块 + 标题/副标题 + 右箭头，一屏只保留一个强调色
class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.route,
    this.onTap,
  }) : assert(route != null || onTap != null);

  final IconData icon;
  final String title;
  final String subtitle;
  final String? route;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (onTap != null) {
            onTap!();
          } else if (route != null) {
            Get.toNamed(route!);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.md,
          ),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(icon, size: 18, color: AppColors.accent),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.tr,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      subtitle.tr,
                      style: const TextStyle(
                        color: AppColors.textTertiary,
                        fontSize: AppFont.caption,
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
