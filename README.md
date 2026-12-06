# MOTA

本地大模型（GGUF）应用：在设备端离线运行开源模型，提供模型商店、API 模型接入与多模型协作。支持 **Android** 与 **Linux 桌面**。

> **当前源码版本 v3.2.1** · Apache License 2.0 · [下载安装包](#下载安装) ⬇️

## 下载安装

> ### ⬇️ 一键下载 [v3.2.1 Release](https://github.com/en9696104-beep/mota/releases/tag/v3.2.1)
>
> 进入 Release 页面后，在 **Assets** 区域下载对应文件（点开即可看到下载次数）：

| 平台 | 安装包 | 大小 | 说明 |
|---|---|---|---|
| Android (arm64) | [mota-v3.2.1-android-arm64.apk](https://github.com/en9696104-beep/mota/releases/download/v3.2.1/mota-v3.2.1-android-arm64.apk) | 181.8 MB | 裸 APK 直链，下载后可直接安装 |
| Linux (x64) | [mota-v3.2.1-linux-x64.tar.gz](https://github.com/en9696104-beep/mota/releases/download/v3.2.1/mota-v3.2.1-linux-x64.tar.gz) | 37.3 MB | 解压后进入 `bundle/` 运行可执行文件 |

- **推荐用应用内更新**：打开 App →「设置 → 检查更新 → 下载并安装」。App 会在下载完成后**自动校验文件大小与 SHA256**，校验不通过绝不安装，并自动切换备用直链重试。这是最稳妥的安装方式。
- 当前可下载的是 **v3.2.1 稳定版**：彻底整治 APK 安装问题（应用内下载校验 + 一键安装），并继承 v3.2.0 的「下载源可选」。
- **关于「下载下来是 zip」**：这是因为点到了**国内备用地址**——文叔叔存的是**交付包 zip**（内含 APK 与说明文件），不是裸 APK，必须**先解压、取出里面的 `.apk` 再安装**。GitHub Release 上的才是可直接安装的裸 APK，两者别混用。备用地址仅作 GitHub 下载慢/中断时的兜底：

  > 备用（zip 交付包，需解压取 APK）：[文叔叔](https://c.wss.ink/f/lfkucpny3ol) · 约 110 MB

### ⚠️ 安装不了？按此排查

1. **确认拿到的是裸 APK**：文件名应以 `.apk` 结尾、大小约 **181.8 MB（190604998 字节）**。如果你手上是一个 zip 包或 HTML 文件，说明下的是备用交付包或网页，不是安装包。
2. **校验哈希**：Release 附了 `SHA256SUMS.txt`，APK 的正确 SHA256 为：
   `44ce0917fa3fda4127ee6fc29dce9c7fe196f97f44b436db54829507bc57f0b8`
   - Linux/macOS：`sha256sum 文件名.apk`
   - Windows：`certutil -hashfile 文件名.apk SHA256`
   - 哈希不符 = 文件未下完整或被替换 → 删掉重下，优先用应用内更新。
3. **签名冲突**：哈希一致仍装不上，多为**旧版签名冲突** → 先卸载已装的 MOTA 再装（本机数据会保留在内部存储）。
4. **未知来源安装**：Android 8+ 首次安装需允许「安装未知应用」权限，按系统弹窗授权即可。

## 功能亮点

- **本地推理**：加载 GGUF 量化模型，数据不出设备
- **模型商店**：浏览/筛选 100+ 开源模型，权重可自选 HF 官方、HF 镜像、魔搭下载，或手动导入本地文件
- **API 模型**：导入 OpenAI 兼容接口配置，可接云端或自建服务
- **多模型协作**：群聊、合作系统角色分工
- **扩展能力**：Ask 人机问答、Work 工作台、记忆、JS 脚本、MCP 客户端
- **检查更新**：多源版本配置，远端商店数据可热更新

## 源码仓库

两个仓库内容同步，均为 `main` 分支、保留完整提交历史：

- 极狐 GitLab（主仓）：**https://jihulab.com/mota-project/mota**
- GitHub（镜像）：**https://github.com/en9696104-beep/mota**

```bash
git clone https://jihulab.com/mota-project/mota.git
# 或
git clone https://github.com/en9696104-beep/mota.git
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
