<#
.SYNOPSIS
    MOTA Windows 桌面版一键构建脚本。
.DESCRIPTION
    在 Windows 10/11 + Visual Studio 2022（Desktop development with C++）+ Flutter 环境下，
    构建 Release 版并打包为 zip（含 SHA256）。
.PARAMETER Version
    可选版本号，默认读取 pubspec.yaml 的 version 字段。
.EXAMPLE
    .\scripts\build_windows.ps1
    .\scripts\build_windows.ps1 -Version 3.5.1
#>
param(
    [string]$Version = ""
)

$ErrorActionPreference = "Stop"

function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

# 定位项目根目录（脚本位于 scripts/）
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

# 解析版本
if ([string]::IsNullOrWhiteSpace($Version)) {
    $line = Select-String -Path "pubspec.yaml" -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
    if (-not $line) { throw "无法从 pubspec.yaml 解析版本号，请通过 -Version 指定" }
    $Version = $line.Matches[0].Groups[1].Value
}
Write-Host "版本: $Version"

Write-Step "检查 Flutter"
$flutterCmd = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutterCmd) { throw "未找到 flutter，请确保 Flutter SDK 已加入 PATH" }
flutter --version

Write-Step "启用 Windows 桌面并获取依赖"
flutter config --enable-windows-desktop
flutter pub get

Write-Step "静态分析"
flutter analyze
if ($LASTEXITCODE -ne 0) { throw "flutter analyze 未通过" }

Write-Step "构建 Release"
flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw "flutter build windows 失败" }

Write-Step "打包"
$src = "build\windows\x64\runner\Release"
if (-not (Test-Path $src)) { throw "找不到构建产物: $src" }
$bundle = "mota-v$Version-windows-x64"
if (Test-Path $bundle) { Remove-Item -Recurse -Force $bundle }
New-Item -ItemType Directory -Path $bundle | Out-Null
Copy-Item -Path "$src\*" -Destination $bundle -Recurse -Force
foreach ($f in @("README.md", "LICENSE", "NOTICE")) {
    if (Test-Path $f) { Copy-Item $f $bundle -Force }
}
$zip = "$bundle.zip"
if (Test-Path $zip) { Remove-Item -Force $zip }
Compress-Archive -Path $bundle -DestinationPath $zip -Force
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
$hash | Out-File "$zip.sha256" -Encoding ascii -NoNewline

Write-Host "`n✅ 构建完成" -ForegroundColor Green
Write-Host "产物: $zip"
Write-Host "SHA256: $hash"
Write-Host "位置: $(Join-Path $Root $zip)"
