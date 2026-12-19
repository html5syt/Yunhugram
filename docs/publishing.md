# 发布与签名说明

版本号在 `pubspec.yaml` 与 `rust/Cargo.toml` 中保持一致。每次提交并上传至 `master` 或 `main` 后，自动检查工作流（`.github/workflows/ci.yml`）会执行格式检查、静态分析、单元测试，并生成各平台调试安装包。

## 正式发布方式

正式发布工作流（`.github/workflows/release.yml`）支持三种触发方式：

1. 在提交消息中加入发布标记，例如：
   `release: 发布 Yunhugram v0.2.0 [release ver="v0.2.0",pre=false,draft=false]`
   工作流会自动核对版本号、为本次提交对齐 `v0.2.0` 标签、汇总版本说明并发布到 GitHub Releases。
2. 直接推送符合 `vX.Y.Z` 格式的标签（默认生成草稿发布，便于人工复核）。
3. 在 GitHub Actions 页面手动运行 `Release` 工作流并指定已有标签。

## 发布产物与校验

- `Yunhugram-android-arm64-v8a.apk`、`Yunhugram-android-armeabi-v7a.apk`、`Yunhugram-android-x86_64.apk`：按处理器架构拆分、使用仓库自定义 JKS 正式签名并通过 `apksigner` 校验的 Android 安装包。
- `Yunhugram-windows-x64.zip`：Windows 64 位便携压缩包。
- `Yunhugram-linux-x64.tar.gz`：Linux 64 位压缩包。
- `Yunhugram-macos.zip`：macOS 应用程序压缩包。
- `Yunhugram-ios-unsigned.zip`：未签名 iOS 检查产物（仅供自签测试，不可直接安装到普通设备）。
- `SHA256SUMS.txt`：本次全部发布文件的 SHA-256 校验摘要。

## Android 正式签名设置

在仓库 `Settings -> Secrets and variables -> Actions` 中填写以下四项仓库密钥（切勿将密钥文件或密码提交进仓库）：

| 名称 | 说明 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 自定义 JKS 签名文件经 Base64 编码后的文本 |
| `ANDROID_KEYSTORE_PASSWORD` | 签名库密码 |
| `ANDROID_KEY_ALIAS` | 签名密钥别名 |
| `ANDROID_KEY_PASSWORD` | 签名密钥密码 |

如果上述四项密钥未填写完整，正式发布不会退回使用调试签名，而是跳过 Android 正式包并在发布说明中写明原因。调试安装包与正式安装包签名不同，覆盖安装前需先卸载旧签名版本。
