import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/my_models_controller.dart';
import '../controllers/store_controller.dart';
import '../data/models/ai_model.dart';
import '../routes/app_routes.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../theme/format_theme.dart';
import 'format_badge.dart';
import 'model_avatar.dart';
import 'model_name_text.dart';
import 'tag_chip.dart';

/// 「我的模型」网格卡片：头像 + 体积 + 名称 + 元信息 + 标签 + 操作按钮
/// 整卡点击进入对话（携带本地 GGUF 路径）
class DownloadedModelCard extends StatelessWidget {
  const DownloadedModelCard({super.key, required this.model});

  final AiModel model;

  /// 进入对话页：按架构路由——GGUF 走 llama.cpp 引擎；
  /// MNN / LiteRT / Apple 引擎适配中，弹优雅提示并阻止进入，防止闪退
  Future<void> _openChat() async {
    if (model.format != ModelFormat.gguf) {
      _showEnginePendingToast(model.format);
      return;
    }
    if (model.isBase) {
      final confirmed = await Get.dialog<bool>(
        AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: AppColors.warning, size: 20),
              const SizedBox(width: 8),
              Text(
                '并非传统对话模型'.tr,
                style: const TextStyle(
                  color: AppColors.warning,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          content: Text(
            'Base 是预训练底座：直接对话通常只会续写文本，不会按指令回答问题。仍要进入对话吗？'
                .tr,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: Text(
                '取消'.tr,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Get.back(result: true),
              child: Text(
                '仍要进入'.tr,
                style: const TextStyle(
                  color: AppColors.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    final controller = Get.find<MyModelsController>();
    final path = controller.pathFor(model.id);
    Get.toNamed(
      AppRoutes.chat,
      arguments: <String, dynamic>{
        'modelId': model.id,
        'modelName': model.name,
        if (path != null) 'modelPath': path,
      },
    );
  }

  /// 引擎适配中的优雅提示：带架构配色的悬浮 Toast（非侵入，自动消失）
  void _showEnginePendingToast(ModelFormat format) {
    Get.snackbar(
      '',
      '',
      titleText: const SizedBox.shrink(),
      messageText: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: FormatTheme.colorOf(format).withValues(alpha: 0.55),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FormatBadge(format: format),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '该架构引擎正在适配中，敬请期待'.tr,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'GGUF 模型可直接对话；其他架构可正常管理文件'.tr,
                    style: const TextStyle(
                      color: AppColors.textTertiary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.hourglass_bottom_rounded,
              size: 16,
              color: FormatTheme.colorOf(format),
            ),
          ],
        ),
      ),
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.transparent,
      boxShadows: [],
      borderRadius: 12,
      margin: const EdgeInsets.all(20),
      duration: const Duration(seconds: 3),
      isDismissible: true,
      animationDuration: const Duration(milliseconds: 280),
      forwardAnimationCurve: Curves.easeOutBack,
    );
  }

  /// 删除前二次确认：模型文件动辄数 GB，防止误触
  Future<void> _confirmDelete() async {
    final controller = Get.find<MyModelsController>();
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '删除模型'.tr,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          '确定要删除该模型文件以释放空间吗？\n\n@name（@size）将从本机移除，如需使用需重新下载。'.trParams({
            'name': model.name,
            'size': model.sizeLabel,
          }),
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text(
              '取消'.tr,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: Text(
              '删除'.tr,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await controller.removeModel(model.id);
  }

  /// 投影器状态条：已装则显示就绪；未装则显示「补装」，点击单独下载投影器。
  /// 用 Obx 监听补装进度；每次 rebuild 同步读取本地投影器文件状态。
  Widget _projectorChip() {
    final store = Get.find<StoreController>();
    return Obx(() {
      final downloading = store.isDownloadingProjector(model.id);
      final progress = store.projectorProgressOf(model.id);
      // 同步读取文件系统，补装完成后随进度清空触发的 rebuild 自动刷新
      final has = StorageService.to.projectorPathFor(model.id) != null;
      final label = downloading
          ? '安装投影器 @p%'.trParams({
              'p': (progress * 100).toInt().toString(),
            })
          : has
              ? '投影器已就绪'.tr
              : '补装投影器'.tr;
      return GestureDetector(
        onTap: downloading ? null : () => store.installProjector(model),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: has && !downloading
                ? AppColors.accentSoft
                : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: has && !downloading
                  ? AppColors.accent.withValues(alpha: 0.5)
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                downloading
                    ? Icons.downloading_rounded
                    : has
                        ? Icons.check_circle_outline_rounded
                        : Icons.view_in_ar_outlined,
                size: 12,
                color: has && !downloading
                    ? AppColors.accent
                    : AppColors.textTertiary,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: has && !downloading
                      ? AppColors.accent
                      : AppColors.textSecondary,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _openChat,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ModelAvatar(
                  name: model.name,
                  colorIndex: model.colorIndex,
                  author: model.author,
                  size: 38,
                ),
                const Spacer(),
                SizeBadge(model.sizeLabel),
              ],
            ),
            const SizedBox(height: 10),
            ModelNameText(
              model.name,
              // 网格卡片有固定高度：3 行足以覆盖全部内置模型名
              maxLines: 3,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                // 架构标签（GGUF 纯白 / MNN 蓝 / LiteRT 渐变 / Apple 钛灰）
                FormatBadge(format: model.format, compact: true),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '@params · @quant · 已就绪'.trParams({
                      'params': model.params,
                      'quant': model.quant,
                    }),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            if (model.needsProjector) ...[
              const SizedBox(height: 6),
              _projectorChip(),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: model.tags.take(2).map((t) => TagChip(t)).toList(),
            ),
            if (model.isBase) ...[
              const SizedBox(height: 4),
              Text(
                'Base · 并非传统对话模型'.tr,
                style: const TextStyle(
                  color: AppColors.warning,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: _openChat,
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '开始对话'.tr,
                        style: const TextStyle(
                          color: Colors.black,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _confirmDelete,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Icon(
                      Icons.delete_outline,
                      color: AppColors.textSecondary,
                      size: 17,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
