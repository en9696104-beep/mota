import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/store_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/filter_panel.dart';
import '../widgets/model_card.dart';

/// Tab 2：模型商店（搜索 + 筛选条 + 模型卡片列表）
/// 7 维筛选收进底部抽屉，首屏只保留搜索、已选 chips 与排序，列表占满屏幕。
class StorePage extends StatelessWidget {
  const StorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<StoreController>();
    return Scaffold(
      appBar: AppBar(
        title: Text('模型商店'.tr),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SearchBar(controller: controller),
          const FilterPanel(),
          Obx(
            () => Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.xs,
                AppSpace.lg,
                AppSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      controller.activeFilterCount == 0
                          ? '全部 @n 个模型'
                              .trParams({'n': '${controller.models.length}'})
                          : '筛选出 @n 个模型'
                              .trParams({'n': '${controller.models.length}'}),
                      style: const TextStyle(
                        color: AppColors.textTertiary,
                        fontSize: AppFont.caption,
                      ),
                    ),
                  ),
                  PopupMenuButton<SortMode>(
                    initialValue: controller.sortBy.value,
                    color: AppColors.surfaceHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    onSelected: controller.setSortBy,
                    itemBuilder: (_) => SortMode.values
                        .map((m) => PopupMenuItem<SortMode>(
                              value: m,
                              height: 38,
                              child: Row(
                                children: [
                                  Icon(
                                    controller.sortBy.value == m
                                        ? Icons.check
                                        : Icons.arrow_drop_down,
                                    size: 15,
                                    color: controller.sortBy.value == m
                                        ? AppColors.accent
                                        : Colors.transparent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    m.label.tr,
                                    style: TextStyle(
                                      color: controller.sortBy.value == m
                                          ? AppColors.accent
                                          : AppColors.textSecondary,
                                      fontSize: AppFont.body,
                                    ),
                                  ),
                                ],
                              ),
                            ))
                        .toList(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.sort,
                            size: 13,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: 5),
                          Obx(
                            () => Text(
                              controller.sortBy.value.label.tr,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: AppFont.body,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.arrow_drop_down,
                            size: 15,
                            color: AppColors.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Obx(
              () => controller.models.isEmpty
                  ? _EmptyResult(
                      hasFilter: controller.activeFilterCount > 0 ||
                          controller.searchQuery.value.isNotEmpty,
                      onClear: () {
                        controller.clearFilters();
                        controller.setSearch('');
                      },
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.lg,
                        AppSpace.xs,
                        AppSpace.lg,
                        AppSpace.xl,
                      ),
                      itemCount: controller.models.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: AppSpace.md),
                      itemBuilder: (_, index) =>
                          ModelCard(model: controller.models[index]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 搜索框：单一主要输入，不堆按钮
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller});

  final StoreController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: TextField(
          onChanged: controller.setSearch,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: AppFont.body,
          ),
          cursorColor: AppColors.accent,
          decoration: InputDecoration(
            hintText: '搜索模型名称 / 厂商 / 描述'.tr,
            hintStyle: const TextStyle(
              color: AppColors.textTertiary,
              fontSize: AppFont.body,
            ),
            prefixIcon: const Icon(
              Icons.search,
              size: 18,
              color: AppColors.textTertiary,
            ),
            suffixIcon: Obx(
              () => controller.searchQuery.value.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      icon: const Icon(
                        Icons.close,
                        size: 16,
                        color: AppColors.textTertiary,
                      ),
                      onPressed: () => controller.setSearch(''),
                    ),
            ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: 10,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult({required this.hasFilter, required this.onClear});

  final bool hasFilter;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.filter_alt_off,
              size: 40,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              hasFilter ? '没有符合筛选条件的模型'.tr : '商店暂无数据'.tr,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppFont.body,
              ),
            ),
            if (hasFilter) ...[
              const SizedBox(height: AppSpace.md),
              TextButton(
                onPressed: onClear,
                child: Text(
                  '清空筛选条件'.tr,
                  style: const TextStyle(color: AppColors.accent),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
