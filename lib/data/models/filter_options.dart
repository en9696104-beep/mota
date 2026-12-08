import 'ai_model.dart';

/// 筛选选项：全部可见。
///
/// 模型库已保证每个维度选项都有 20+ 模型（见 test/filter_options_test.dart
/// 的数据完整性契约），因此不再按数量隐藏任何选项——用户能看到完整的
/// 厂商 / 协议 / 领域列表。函数保留是为了让 UI 与测试共用同一取选项口径。
List<String> optionsWithMinCount({
  required Iterable<AiModel> models,
  required Iterable<String> options,
  required String? Function(AiModel model) selector,
  int minCount = 20,
}) {
  // 保留原始顺序，全部返回；minCount 仅作为文档契约，不再过滤。
  return options.toList();
}

/// 能力维度：全部可见（每个能力均有 20+ 模型）
List<ModelCapability> capabilitiesWithMinCount(
  Iterable<AiModel> models, {
  int minCount = 20,
}) {
  return ModelCapability.values.toList();
}

/// 架构维度：返回数据集中**实际存在**的架构。
///
/// MNN / LiteRT / Apple 目前无 GGUF 量化模型可下载，若硬塞进筛选会让用户
/// 点进空列表。这里按数据生成选项；未来商店收录这些架构的模型后会自动出现。
List<ModelFormat> formatsWithMinCount(
  Iterable<AiModel> models, {
  int minCount = 20,
}) {
  final present = models.map((m) => m.format).toSet().toList();
  return present.isEmpty ? <ModelFormat>[ModelFormat.gguf] : present;
}

/// 统计某选项的模型数，供 UI 在选项旁显示「(n)」徽标。
int countFor({
  required Iterable<AiModel> models,
  required String option,
  required String? Function(AiModel model) selector,
}) {
  return models.where((m) => selector(m) == option).length;
}
