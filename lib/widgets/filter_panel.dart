import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/store_controller.dart';
import '../data/models/ai_model.dart';
import '../data/models/filter_options.dart';
import '../services/model_repository.dart';
import '../theme/app_theme.dart';
import '../theme/format_theme.dart';

/// 商店首屏的筛选条：一个「筛选」入口 + 已选条件 chips（点 chip 即取消）。
/// 完整的 7 维面板通过 [FilterSheet] 以底部抽屉呈现，让列表占满屏幕。
class FilterPanel extends StatelessWidget {
  const FilterPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<StoreController>();
    return Obx(
      () {
        final chips = _activeChips(controller);
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.sm,
            AppSpace.lg,
            AppSpace.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => FilterSheet.show(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.tune,
                            size: 15,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            '筛选',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: AppFont.body,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (controller.activeFilterCount > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: const BoxDecoration(
                                color: AppColors.accent,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${controller.activeFilterCount}',
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  if (controller.activeFilterCount > 0)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: controller.clearFilters,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: AppSpace.xs,
                          vertical: 8,
                        ),
                        child: Text(
                          '清空',
                          style: TextStyle(
                            color: AppColors.textTertiary,
                            fontSize: AppFont.caption,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (chips.isNotEmpty) ...[
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  children: chips,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// 已选条件 → 可点击取消的 chip
  List<Widget> _activeChips(StoreController controller) {
    final chips = <Widget>[];
    void add(String label, VoidCallback onRemove) {
      chips.add(
        GestureDetector(
          onTap: onRemove,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 9,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontSize: AppFont.caption,
                  ),
                ),
                const SizedBox(width: 3),
                const Icon(
                  Icons.close,
                  size: 11,
                  color: AppColors.accent,
                ),
              ],
            ),
          ),
        ),
      );
    }

    for (final f in controller.selectedFormats) {
      add(f.label, () => controller.toggleFormat(f));
    }
    for (final b in controller.selectedSizes) {
      add(b.label, () => controller.toggleSize(b));
    }
    for (final c in controller.selectedCapabilities) {
      add(c.label, () => controller.toggleCapability(c));
    }
    for (final d in controller.selectedDomains) {
      add(d.tr, () => controller.toggleDomain(d));
    }
    for (final v in controller.selectedVerticals) {
      add(v.tr, () => controller.toggleVertical(v));
    }
    for (final v in controller.selectedVendors) {
      add(v, () => controller.toggleVendor(v));
    }
    for (final l in controller.selectedLicenses) {
      add(l, () => controller.toggleLicense(l));
    }
    return chips;
  }
}

/// 7 维筛选的底部抽屉。筛选实时生效，底部按钮只负责关闭。
class FilterSheet {
  FilterSheet._();

  static Future<void> show() {
    final controller = Get.find<StoreController>();
    return Get.bottomSheet<void>(
      SafeArea(
        child: _FilterSheetBody(controller: controller),
      ),
      backgroundColor: AppColors.background,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.xl),
        ),
      ),
    );
  }
}

class _FilterSheetBody extends StatelessWidget {
  const _FilterSheetBody({required this.controller});

  final StoreController controller;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 拖拽指示条
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: AppSpace.sm),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.surfaceHigh,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.md,
              AppSpace.lg,
              AppSpace.sm,
            ),
            child: Row(
              children: [
                const Text(
                  '筛选模型',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: AppFont.heading,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Obx(
                  () => controller.activeFilterCount == 0
                      ? const SizedBox.shrink()
                      : GestureDetector(
                          onTap: controller.clearFilters,
                          child: const Text(
                            '清空筛选',
                            style: TextStyle(
                              color: AppColors.textTertiary,
                              fontSize: AppFont.body,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              child: _DimensionSections(controller: controller),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.sm,
              AppSpace.lg,
              AppSpace.lg,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(
                top: BorderSide(color: AppColors.border, width: 0.5),
              ),
            ),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
              onPressed: () => Get.back(),
              child: Obx(
                () => Text(
                  '查看 @n 个模型'
                      .trParams({'n': '${controller.models.length}'}),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DimensionSections extends StatelessWidget {
  const _DimensionSections({required this.controller});

  final StoreController controller;

  @override
  Widget build(BuildContext context) {
    // Obx：领域/垂直等选项为动态 getter，目录就绪或更新后自动刷新
    return Obx(() {
      final models = ModelRepository.to.models;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FormatDimensionTitle(formats: formatsWithMinCount(models)),
          _DimensionTitle(
            title: '大小',
            options: _visibleSizeLabels(models),
            selected: controller.selectedSizes.map((b) => b.label).toList(),
            onToggle: (label) {
              final bucket =
                  SizeBucket.values.firstWhere((b) => b.label == label);
              controller.toggleSize(bucket);
            },
          ),
          _DimensionTitle(
            title: '能力',
            options: capabilitiesWithMinCount(models)
                .map((c) => c.label)
                .toList(),
            selected:
                controller.selectedCapabilities.map((c) => c.label).toList(),
            onToggle: (label) {
              final cap = ModelCapability.values
                  .firstWhere((c) => c.label == label);
              controller.toggleCapability(cap);
            },
          ),
          _DimensionTitle(
            title: '领域',
            options: optionsWithMinCount(
              models: models,
              options: controller.domainOptions,
              selector: (m) => m.domain,
            ),
            selected: controller.selectedDomains.toList(),
            onToggle: controller.toggleDomain,
            translateOptions: true,
          ),
          _DimensionTitle(
            title: '垂直',
            options: optionsWithMinCount(
              models: models,
              options: controller.verticalOptions,
              selector: (m) => m.vertical,
            ),
            selected: controller.selectedVerticals.toList(),
            onToggle: controller.toggleVertical,
            translateOptions: true,
          ),
          if (controller.selectedVerticals.contains('Base')) ...[
            const SizedBox(height: 6),
            const _BaseHint(),
          ],
          _DimensionTitle(
            title: '厂商',
            options: optionsWithMinCount(
              models: models,
              options: controller.vendorOptions,
              selector: (m) => m.vendor,
            ),
            selected: controller.selectedVendors.toList(),
            onToggle: controller.toggleVendor,
          ),
          _DimensionTitle(
            title: '协议',
            options: optionsWithMinCount(
              models: models,
              options: controller.licenseOptions,
              selector: (m) => m.license,
            ),
            selected: controller.selectedLicenses.toList(),
            onToggle: controller.toggleLicense,
          ),
        ],
      );
    });
  }

  /// 大小档位：全部显示（每个档位均保证 20+ 模型）
  List<String> _visibleSizeLabels(List<AiModel> models) {
    return SizeBucket.values.map((b) => b.label).toList();
  }
}

class _DimensionTitle extends StatelessWidget {
  const _DimensionTitle({
    required this.title,
    required this.options,
    required this.selected,
    required this.onToggle,
    this.translateOptions = false,
  });

  final String title;
  final List<String> options;
  final List<String> selected;
  final ValueChanged<String> onToggle;

  /// 选项文案走翻译表（领域/垂直等数据值在英文界面显示英文）
  final bool translateOptions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.tr,
            style: const TextStyle(
              color: AppColors.textTertiary,
              fontSize: AppFont.caption,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: options.map((opt) {
              final isSelected = selected.contains(opt);
              final display = translateOptions ? opt.tr : opt;
              return GestureDetector(
                onTap: () => onToggle(opt),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.accentSoft
                        : AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: isSelected
                          ? AppColors.accent
                          : Colors.transparent,
                    ),
                  ),
                  child: Text(
                    display,
                    style: TextStyle(
                      color: isSelected
                          ? AppColors.accent
                          : AppColors.textSecondary,
                      fontSize: AppFont.body,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

/// 架构维度标题行 + 专属配色 Chip 行
/// - GGUF 纯白 / MNN 科技蓝 / LiteRT 谷歌四色渐变 / Apple 钛金属灰
class _FormatDimensionTitle extends StatelessWidget {
  const _FormatDimensionTitle({required this.formats});

  /// 满足最少模型数的架构（MNN / LiteRT / Apple 适配中、无数据时隐藏）
  final List<ModelFormat> formats;

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<StoreController>();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '架构'.tr,
            style: const TextStyle(
              color: AppColors.textTertiary,
              fontSize: AppFont.caption,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Obx(() {
            final selected = controller.selectedFormats;
            return Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: formats.map((format) {
                final isSelected = selected.contains(format);
                return GestureDetector(
                  onTap: () => controller.toggleFormat(format),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      gradient: (format == ModelFormat.litert && isSelected)
                          ? FormatTheme.gradientOf(format)
                          : null,
                      color: format == ModelFormat.litert
                          ? (isSelected
                              ? null
                              : FormatTheme.softOf(format))
                          : (isSelected
                              ? FormatTheme.selectedOf(format)
                              : FormatTheme.softOf(format)),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(
                        color: isSelected
                            ? FormatTheme.colorOf(format)
                            : FormatTheme.colorOf(format)
                                .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (format == ModelFormat.litert && isSelected) ...[
                          Container(
                            width: 5,
                            height: 5,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          format.label,
                          style: TextStyle(
                            color: FormatTheme.textColorOf(
                              format,
                              selected: isSelected,
                            ),
                            fontSize: AppFont.body,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          }),
        ],
      ),
    );
  }
}


/// 选中 Base 时的醒目提示：避免把预训练底座当成对话模型使用
class _BaseHint extends StatelessWidget {
  const _BaseHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 15,
            color: AppColors.warning,
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Text(
              'Base 并非传统对话模型，直接对话通常只会续写文本而非回答问题。'
                  .tr,
              style: const TextStyle(
                color: AppColors.warning,
                fontSize: AppFont.caption,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
