import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/store_controller.dart';
import '../data/models/ai_model.dart';
import '../data/models/filter_options.dart';
import '../services/model_repository.dart';
import '../theme/app_theme.dart';
import '../theme/format_theme.dart';

/// 多维度筛选面板：大小 / 厂商 / 领域 / 垂直 / 协议
/// 维度之间 AND，维度内部 OR（多选组合过滤）
class FilterPanel extends StatelessWidget {
  const FilterPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<StoreController>();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头部：展开/收起 + 激活条件数 + 清空
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: controller.togglePanel,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  const Icon(Icons.tune, size: 16, color: AppColors.accent),
                  const SizedBox(width: 8),
                  Text(
                    '多维度筛选'.tr,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Obx(() {
                    final n = controller.activeFilterCount;
                    if (n == 0) {
                      return Text(
                        '未筛选'.tr,
                        style: const TextStyle(
                          color: AppColors.textTertiary,
                          fontSize: 11.5,
                        ),
                      );
                    }
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '@count 个条件'.trParams({'count': '$n'}),
                        style: const TextStyle(
                          color: AppColors.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  }),
                  const Spacer(),
                  // 清空
                  Obx(() {
                    if (controller.activeFilterCount == 0) {
                      return const SizedBox.shrink();
                    }
                    return GestureDetector(
                      onTap: controller.clearFilters,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '清空'.tr,
                          style: const TextStyle(
                            color: AppColors.accent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    );
                  }),
                  Obx(
                    () => AnimatedRotation(
                      turns: controller.panelExpanded.value ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: const Icon(
                        Icons.expand_more,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 展开的维度区（小屏防溢出：限高 + 滚动，修复分类展示不全）
          Obx(
            () => AnimatedCrossFade(
              duration: const Duration(milliseconds: 180),
              crossFadeState: controller.panelExpanded.value
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.55,
                ),
                child: SingleChildScrollView(
                  child: _DimensionSections(controller: controller),
                ),
              ),
              secondChild: const SizedBox(width: double.infinity),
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
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(color: AppColors.border, height: 1),
            const SizedBox(height: 10),
            // 架构维度：专属极客配色 Chip（置顶，最基础的筛选维度）
            _FormatDimensionTitle(
              formats: formatsWithMinCount(models),
            ),
            _DimensionTitle(
              title: '大小',
              options: _visibleSizeLabels(models),
              selected: controller.selectedSizes.map((b) => b.label).toList(),
              onToggle: (label) {
                final bucket = SizeBucket.values
                    .firstWhere((b) => b.label == label);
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
        ),
      );
    });
  }

  /// 大小档位：只显示模型数 ≥20 的档位（全部不足时回退全部）
  List<String> _visibleSizeLabels(List<AiModel> models) {
    final visible = SizeBucket.values.where((bucket) {
      final count =
          models.where((m) => bucket.matches(m.sizeInGB)).length;
      return count >= 20;
    }).toList();
    final buckets = visible.isEmpty ? SizeBucket.values : visible;
    return buckets.map((b) => b.label).toList();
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
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.tr,
            style: const TextStyle(
              color: AppColors.textTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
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
                    borderRadius: BorderRadius.circular(8),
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
                      fontSize: 12,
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
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '架构'.tr,
            style: const TextStyle(
              color: AppColors.textTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Obx(() {
            final selected = controller.selectedFormats;
            return Wrap(
              spacing: 6,
              runSpacing: 6,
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
                      // LiteRT 选中时直接铺渐变底色；其余用半透明主色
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
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? FormatTheme.colorOf(format)
                            : FormatTheme.colorOf(format).withValues(alpha: 0.35),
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
                            fontSize: 12,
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
