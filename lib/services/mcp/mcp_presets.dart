/// 外部应用（MCP 服务器）预设目录。
///
/// 像 ChatGPT 的「连接器」一样，用户不必知道 MCP 协议细节：
/// 点一个应用、必要时填一个 Key，就能把外部工具接进本地模型。
///
/// 说明：
/// - 无鉴权的公共端点可直接连接（DeepWiki / Context7 / Microsoft Learn 等）；
/// - 需要 Key 的端点统一走 `Authorization: Bearer <key>`，或把 Key 拼进 URL；
/// - 仅支持 OAuth 的端点（Notion / Linear 等）暂不列入，避免点了必然失败。
class McpPreset {
  const McpPreset({
    required this.id,
    required this.name,
    required this.summary,
    required this.endpoint,
    this.inputLabel,
    this.inputHint,
    this.secret = false,
    this.headerName,
    this.headerPrefix = 'Bearer ',
    this.docsUrl,
  });

  /// 稳定标识（用于记录最近使用 / 测试）
  final String id;

  /// 应用名（卡片标题）
  final String name;

  /// 一句话说明能力
  final String summary;

  /// 端点模板，`{input}` 会被用户输入替换（URL 场景）
  final String endpoint;

  /// 需要用户填写的字段名；为 null 表示开箱即用
  final String? inputLabel;

  /// 输入框提示
  final String? inputHint;

  /// 敏感输入（Key / Token），输入框遮挡
  final bool secret;

  /// 输入值放入哪个请求头；为 null 表示拼进 URL
  final String? headerName;

  /// 请求头前缀，默认 `Bearer `
  final String headerPrefix;

  /// 官方文档
  final String? docsUrl;

  /// 是否需要用户输入
  bool get needsInput => inputLabel != null;

  /// 解析最终端点：把 `{input}` 替换成用户输入
  String resolveUrl([String? input]) {
    final value = (input ?? '').trim();
    if (!endpoint.contains('{input}')) return endpoint;
    return endpoint.replaceAll('{input}', Uri.encodeComponent(value));
  }

  /// 解析鉴权头
  Map<String, String> resolveHeaders([String? input]) {
    final value = (input ?? '').trim();
    final header = headerName;
    if (header == null || value.isEmpty) return const <String, String>{};
    return <String, String>{header: '$headerPrefix$value'};
  }
}

/// 预设目录（按「开箱即用 → 需 Key」排序）
const List<McpPreset> mcpPresets = <McpPreset>[
  McpPreset(
    id: 'deepwiki',
    name: 'DeepWiki',
    summary: '任意 GitHub 仓库的文档速读与问答',
    endpoint: 'https://mcp.deepwiki.com/mcp',
    docsUrl: 'https://docs.devin.ai/work-with-devin/deepwiki-mcp',
  ),
  McpPreset(
    id: 'context7',
    name: 'Context7',
    summary: '查询库/框架的最新版本文档与示例代码',
    endpoint: 'https://mcp.context7.com/mcp',
    docsUrl: 'https://github.com/upstash/context7',
  ),
  McpPreset(
    id: 'microsoft-learn',
    name: 'Microsoft Learn',
    summary: '微软官方文档与代码示例检索',
    endpoint: 'https://learn.microsoft.com/api/mcp',
  ),
  McpPreset(
    id: 'cloudflare-docs',
    name: 'Cloudflare Docs',
    summary: 'Cloudflare 产品文档检索',
    endpoint: 'https://docs.mcp.cloudflare.com/mcp',
  ),
  McpPreset(
    id: 'gitmcp',
    name: 'GitMCP',
    summary: '把指定 GitHub 仓库变成可问答的知识库',
    endpoint: 'https://gitmcp.io/{input}',
    inputLabel: '仓库（owner/repo）',
    inputHint: '例如 flutter/flutter',
    docsUrl: 'https://gitmcp.io',
  ),
  McpPreset(
    id: 'huggingface',
    name: 'Hugging Face',
    summary: '检索模型 / 数据集 / Spaces',
    endpoint: 'https://huggingface.co/mcp',
    inputLabel: 'HF Access Token',
    inputHint: 'hf_ 开头，在账号 Settings → Access Tokens 创建',
    secret: true,
    headerName: 'Authorization',
    docsUrl: 'https://huggingface.co/settings/tokens',
  ),
  McpPreset(
    id: 'github',
    name: 'GitHub',
    summary: '仓库、Issue、PR 与代码检索',
    endpoint: 'https://api.githubcopilot.com/mcp/',
    inputLabel: 'GitHub PAT',
    inputHint: '需 repo / read:org 权限',
    secret: true,
    headerName: 'Authorization',
    docsUrl: 'https://github.com/settings/tokens',
  ),
  McpPreset(
    id: 'exa',
    name: 'Exa',
    summary: '面向 AI 的语义网络搜索',
    endpoint: 'https://mcp.exa.ai/mcp?exaApiKey={input}',
    inputLabel: 'Exa API Key',
    inputHint: '在 dashboard.exa.ai 获取',
    secret: true,
    docsUrl: 'https://docs.exa.ai',
  ),
  McpPreset(
    id: 'tavily',
    name: 'Tavily',
    summary: '实时联网搜索与网页抽取',
    endpoint: 'https://mcp.tavily.com/mcp/?tavilyApiKey={input}',
    inputLabel: 'Tavily API Key',
    inputHint: 'tvly- 开头，在 app.tavily.com 获取',
    secret: true,
    docsUrl: 'https://docs.tavily.com',
  ),
];

/// 按 id 取预设（未知返回 null）
McpPreset? mcpPresetById(String id) {
  for (final preset in mcpPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}
