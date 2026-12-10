# MOTA

本地大模型（GGUF）应用：在设备端离线运行开源模型，提供模型商店、API 模型接入与多模型协作。支持 **Android** 与 **Linux 桌面**。

> **当前源码版本 v3.5.0** · Apache License 2.0 · [下载安装包](#下载安装) ⬇️

## 下载安装

> ### ⬇️ 一键下载 [v3.5.0 Release](https://github.com/en9696104-beep/mota/releases/tag/v3.5.0)
>
> 进入 Release 页面后，在 **Assets** 区域下载对应文件（点开即可看到下载次数）：

| 平台 | 安装包 | 大小 | 说明 |
|---|---|---|---|
| Android (arm64) | [mota-v3.5.0-android-arm64.apk](https://github.com/en9696104-beep/mota/releases/download/v3.5.0/mota-v3.5.0-android-arm64.apk) | 103.7 MB | 裸 APK 直链，下载后可直接安装 |
| Linux (x64) | [mota-v3.5.0-linux-x64.tar.gz](https://github.com/en9696104-beep/mota/releases/download/v3.5.0/mota-v3.5.0-linux-x64.tar.gz) | 37.5 MB | 解压后进入 `bundle/` 运行可执行文件 |

- **推荐用应用内更新**：打开 App →「设置 → 检查更新 → 下载并安装」。App 会在下载完成后**自动校验文件大小与 SHA256**，校验不通过绝不安装，并自动切换备用直链重试。这是最稳妥的安装方式。
- 当前可下载的是 **v3.5.0 稳定版**：新增一键导入（DeepSeek / ChatGPT 对话与 DSH 插件）、连接外部应用（MCP 预设 + 配置导入）、模型商店扩至 1139 个，每个筛选项都真实补齐到 20+（全部可见），新增 Base 分类、GPT-1 / GPT-2 全系列与 MNN / LiteRT / Apple 架构模型，继承 v3.4.0 投影器可选、v3.3.0 手机操控电脑与 v3.2.1 的应用内下载校验安装。
- **关于「下载下来是 zip」**：这是因为点到了**国内备用地址**——文叔叔存的是**交付包 zip**（内含 APK 与说明文件），不是裸 APK，必须**先解压、取出里面的 `.apk` 再安装**。GitHub Release 上的才是可直接安装的裸 APK，两者别混用。备用地址仅作 GitHub 下载慢/中断时的兜底：

  > 备用（zip 交付包，需解压取 APK）：[文叔叔](https://c.wss.ink/f/6a8v3yjyc43) · 约 142 MB

### ⚠️ 安装不了？按此排查

1. **确认拿到的是裸 APK**：文件名应以 `.apk` 结尾、大小约 **103.7 MB（108773476 字节）**。如果你手上是一个 zip 包或 HTML 文件，说明下的是备用交付包或网页，不是安装包。
2. **校验哈希**：Release 附了 `SHA256SUMS.txt`，APK 的正确 SHA256 为：
   `ced2e2ef2009875956a676401cd2b0db80cf12175fd0bf63e845cd0777c2e7cf`
   - Linux/macOS：`sha256sum 文件名.apk`
   - Windows：`certutil -hashfile 文件名.apk SHA256`
   - 哈希不符 = 文件未下完整或被替换 → 删掉重下，优先用应用内更新。
3. **签名冲突**：哈希一致仍装不上，多为**旧版签名冲突** → 先卸载已装的 MOTA 再装（本机数据会保留在内部存储）。
4. **未知来源安装**：Android 8+ 首次安装需允许「安装未知应用」权限，按系统弹窗授权即可。

## 功能亮点

- **本地推理**：加载 GGUF 量化模型，数据不出设备
- **模型商店**：1139 个开源模型，领域 / 垂直 / 厂商 / 协议 / 能力 / 体积 / 架构七维筛选，每个选项都真实拥有 20+ 模型且全部可见；权重可自选 HF 官方、HF 镜像、魔搭下载，或手动导入本地文件
- **关键词搜索**：搜索覆盖名称 / 厂商 / 描述 / 标签 / 参数量 / 量化 / 领域 / 能力 / 架构；空格分隔多个关键词为 AND 关系，内置同义词（视觉 / vision、语音 / asr、绘图、代码、推理、向量、Base、GGUF / MNN / LiteRT / Apple 等），首屏提供热门关键词一键搜索；全部 1139 个模型下载地址经 HEAD 实测可达（含字节跳动 40 个唯一链接，全 200）
- **投影器可选**（v3.4.0）：下载 OCR / 视觉 / 语音等多模态模型时可关闭投影器，只下主模型省流量与空间；日后想用多模态，在「我的模型」卡片点「补装投影器」单独补下即可
- **API 模型**：导入 OpenAI 兼容接口配置，可接云端或自建服务
- **BMOE 专家卸载**（v3.5.0）：通过 OpenAI 兼容协议连接本机运行的 [BigMoeOnEdge](https://github.com/Helldez/BigMoeOnEdge) 服务，运行超过内存大小的 MoE 模型（专家按需从磁盘流式加载）。提供四种专家卸载模式：自动规划（`--auto`）、专家流式 + 内存缓存（ `--moe-stream --cache-mb auto`）、专家流式 + 显卡缓存（`--device-cache-mb auto`）、关闭卸载纯 mmap；一键生成启动命令、测试连通性、添加后即可在「API 模型」中直接对话。引擎为 Helldez 的 **Apache-2.0** 开源项目，MOTA 仅通过 HTTP API 接入，未复制其源码
- **多模型协作**：群聊、合作系统角色分工
- **扩展能力**：Ask 人机问答、Work 工作台、记忆、JS 脚本、DSH 插件、MCP 客户端
- **四架构真实模型**（v3.5.0）：MNN（阿里淘宝 MNN 官方 24 款，权重 + 配置成对）、LiteRT（Google litert-community 为主，28 款）、Apple Core ML（WhisperKit 36 款组件），加上 GGUF 共四种架构均可筛选且各 20+
- **LFM 厂商**（v3.5.0）：Liquid AI LFM 全系列 41 款（LFM2 / LFM2.5 / LFM3），覆盖 GGUF 与 MNN；非 GGUF 架构标注「适配中」，暂不支持直接对话
- **字节跳动厂商**（v3.5.0）：新增「字节跳动」厂商筛选，37 款真实模型（Seed-Coder / Seed-OSS / UI-TARS / SeedVR2），其中 UI-TARS 视觉模型均带投影器，Base 底座标注非对话警告
- **Base 分类**（v3.5.0）：新增「Base」垂直分类（71 个预训练底座），含 GPT-1 社区复刻与 GPT-2 124M / 355M / 774M / 1.5B 全系列，以及 Qwen / Llama / Mistral / Phi 的 BASE 版本；卡片、筛选与进入对话前均明确警告 **Base 并非传统对话模型**
- **一键导入**（v3.5.0）：DeepSeek / ChatGPT 导出的 JSON、JSONL、Markdown、HTML 与 zip 自动识别，对话进「历史」只读查看；同包内的 DSH 插件自动安装
- **连接外部应用**（v3.5.0）：像 ChatGPT 连接器一样，一键接入 DeepWiki、Context7、Microsoft Learn、Cloudflare、GitMCP、Hugging Face、GitHub、Exa、Tavily，也能整段粘贴 `mcpServers` 配置
- **DSH 插件兼容**（v3.5.0）：多入口清单、异步 / 默认导出 `apply`、CommonJS、位置参数 `defineTool`、`inputSchema` / `handler`、`ctx.command` 均可运行
- **手机操控电脑**（v3.4.0）：像 computer-use 一样让手机看屏幕、点鼠标、敲键盘操控电脑干活，支持实时远程操控与自然语言任务调度两种模式
- **检查更新**：多源版本配置，远端商店数据可热更新

### 📱 手机操控电脑（Work 工作台）

手机和电脑都装 MOTA、在同一局域网内，即可配对后操控：

1. **电脑端**：打开「工作台」，开启"被控服务（允许局域网访问）"，把本机权限档位切到 **桌面操控**（只看屏+鼠标键盘）或 **完全权限**（含文件/命令）；记下 6 位配对码。
2. **手机端**：打开「工作台 → 添加设备」，填电脑的 `http://IP:端口`，平台选桌面；首次下发任务或远程操控时输入配对码。
3. **两种玩法**：
   - **远程操控**（设备卡上的显示器图标）：实时看电脑屏幕，点屏=左键、长按=右键、拖动=拖拽，底部可输入文字、按 Ctrl+C / Win / Enter 等快捷键。
   - **任务调度**（设备卡上的闪电图标）：用自然语言描述任务，本地模型拆解为"截图 → 点击 → 输入"步骤后自动执行；敏感动作走人工审批。

> 桌面 GUI 自动化依赖系统工具：Linux 需 `xdotool` +（`imagemagick`/`scrot`/`gnome-screenshot` 任一），macOS 需系统辅助功能授权，Windows 用 PowerShell 内置能力。所有动作都经权限档位与护栏校验，危险操作强制审批。

## 源码仓库

GitHub 为主仓（更新最及时），极狐 GitLab 为国内镜像（可能滞后一个版本）：

- GitHub（主仓）：**https://github.com/en9696104-beep/mota**
- 极狐 GitLab（国内镜像）：**https://jihulab.com/mota-project/mota**

```bash
git clone https://github.com/en9696104-beep/mota.git
# 或（国内网络更稳，但可能滞后）
git clone https://jihulab.com/mota-project/mota.git
```

仓库根目录的 `update.json` 与 `assets/store_data.json` 是纯静态 JSON，作为「检查更新」与「商店数据」的远端数据源（多源回退、无需自建后端）。App 内置三个源、按序回退：

- `https://jihulab.com/mota-project/mota/-/raw/main/update.json` — 极狐，国内最快（主源）
- `https://gcore.jsdelivr.net/gh/en9696104-beep/mota@main/update.json` — jsDelivr CDN（海外兜底）
- `https://raw.githubusercontent.com/en9696104-beep/mota/main/update.json` — GitHub Raw（兜底）

`store_data.json` 路径相同（在以上地址末尾接 `assets/store_data.json`）。

## 从源码构建

需要 Flutter SDK（Dart 3）。

```bash
flutter pub get
flutter test                     # 单元测试 / Widget 测试
flutter build apk --release      # Android
flutter build linux --release    # Linux x64
```

Android 产物需满足 16KB 页对齐（本项目已验证所有 ELF64 动态库兼容）。Linux 产物位于 `build/linux/x64/release/bundle/`。

### Windows x64

Flutter 的 `build windows` **只能在 Windows 主机上执行**（依赖 Visual Studio 的 MSVC 工具链），Linux/macOS 无法交叉编译。两种方式：

```powershell
# 方式一：本地构建（Windows 10/11 + VS2022 "Desktop development with C++" + Flutter）
.\scripts\build_windows.ps1
```

- 方式二：推送 `v*` 标签或在 Actions 页手动触发 **Build Windows** 工作流，runner 会自动构建并把 zip 上传到 Artifacts / Release。

产物为 `mota-v<版本>-windows-x64.zip`，解压后运行 `mota.exe`（同目录 `data/` 为运行资源，不可拆分）。原生推理依赖 llamadart 的 llama.cpp Windows 二进制（Vulkan，无 GPU 回退 CPU），无需额外安装。

## 许可证与版权

本项目采用 **Apache License 2.0**：

- 完整条款：[LICENSE](LICENSE)（与 apache.org 官方全文逐字节一致）
- 归属声明与第三方素材说明：[NOTICE](NOTICE)

> Copyright 2026 The MOTA Project Authors

选择 Apache 2.0 而不是 MIT，主要因为它对**版权与专利**的保护更完整：

| 条款 | 作用 |
|---|---|
| 第 2、3 条 | 明确授予版权与**专利许可**，附带专利诉讼终止（报复）条款 |
| 第 4 条 | 再分发必须**保留版权声明、NOTICE 与变更说明**，署名不会被抹掉 |
| 第 6 条 | **商标不授权**——第三方模型名称/标识不受本项目许可证覆盖 |
| 第 7、8 条 | 无担保与责任限制，适合分发可运行的二进制 |

**再分发时请做到**：

1. 保留 `LICENSE` 与 `NOTICE` 原文；
2. 修改过的文件注明变更；
3. 分发 APK / Linux 包等二进制时，随附 `LICENSE` 与 `NOTICE` 副本；
4. 第三方依赖、模型权重、图标与商标各自遵循其原许可证。

`pubspec.yaml` 列出全部 Dart/Flutter 依赖，各包许可证随包分发；模型权重与图标相关声明见 [NOTICE](NOTICE)。本项目不内置也不分发任何模型权重。
