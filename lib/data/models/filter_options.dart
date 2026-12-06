import 'ai_model.dart';

/// 筛选选项的可见性规则：只展示模型数 ≥ [minCount] 的选项，
/// 避免用户点进一个「空筛选」。若某维度所有选项都不足阈值，
/// 则回退展示全部（保证维度不会整体消失）。
///
/// 纯函数，便于单测；UI 与测试共用同一规则。
List<String> optionsWithMinCount({
  required Iterable<AiModel> models,
  required Iterable<String> options,
  required String? Function(AiModel model) selector,
  int minCount = 20,
}) {
  final counts = <String, int>{};
  for (final model in models) {
    final key = selector(model);
    if (key == null || key.isEmpty) continue;
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final all = options.toList();
  final visible =
      all.where((option) => (counts[option] ?? 0) >= minCount).toList();
  return visible.isEmpty ? all : visible;
}

/// 能力维度：按 effectiveCapabilities 统计
List<ModelCapability> capabilitiesWithMinCount(
  Iterable<AiModel> models, {
  int minCount = 20,
}) {
  final counts = <ModelCapability, int>{};
  for (final model in models) {
    for (final capability in model.effectiveCapabilities) {
      counts[capability] = (counts[capability] ?? 0) + 1;
    }
  }
  final visible = ModelCapability.values
      .where((c) => (counts[c] ?? 0) >= minCount)
      .toList();
  return visible.isEmpty ? ModelCapability.values.toList() : visible;
}

/// 架构维度：只展示有模型且数量达标的架构（MNN / LiteRT / Apple 适配中时隐藏）
List<ModelFormat> formatsWithMinCount(
  Iterable<AiModel> models, {
  int minCount = 20,
}) {
  final counts = <ModelFormat, int>{};
  for (final model in models) {
    counts[model.format] = (counts[model.format] ?? 0) + 1;
  }
  final visible = ModelFormat.values
      .where((f) => (counts[f] ?? 0) >= minCount)
      .toList();
  return visible.isEmpty ? ModelFormat.values.toList() : visible;
}
