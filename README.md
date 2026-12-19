# Yunhugram

<div align="center">
  <img src="assets/app_icon.png" width="128" height="128" alt="Yunhugram 图标" />
  <p>Telegram 风格的跨平台云湖聊天客户端</p>
  <p>界面与交互参照 <a href="https://github.com/DrKLO/Telegram">Telegram Android</a> 与 <a href="https://github.com/telegramdesktop/tdesktop">Telegram Desktop</a> 制作</p>
</div>

---

## 项目简介

**Yunhugram** 是一款跨平台云湖即时聊天客户端，采用 Flutter 界面与 Rust 核心库（`yhlib`）开发。宽屏和桌面端呈现 Telegram Desktop 三栏布局，窄屏和移动端呈现 Telegram Android 移动端布局，同时兼顾流畅滚动体验与多平台一致的操作习惯。

> **免责声明**：
> 1. 本项目为第三方开源客户端，与云湖及 Telegram 官方不存在任何授权、合作或隶属关系。
> 2. 第三方产品名称、界面参考素材与相关权利归各自原权利人所有。

---

## 主要功能

### 账号与登录
- 支持手机号、邮箱登录与新账号注册，支持滑动验证与图形验证。
- 支持同设备保存并切换多个云湖账号，各账号聊天数据与设置相互独立。

### 双端独立界面
- **横屏与桌面端**：左侧聊天文件夹栏、会话列表、聊天主区与右侧资料侧栏，支持悬浮资料窗口、独立音视频通话窗口与系统托盘账号信息显示。
- **竖屏与移动端**：底部悬浮导航栏、手势返回、移动端个人资料页、圆角语音视频通话面板与最小化悬浮球。

### 聊天与媒体浏览
- 支持文字、图片、视频、文件、语音录制与波形试听、贴纸、表情包、富文本（Markdown）、网页片段（HTML）与交互卡片（A2UI）消息。
- 支持群看板、引用回复、带头像的编辑记录查看、消息撤回保留（防撤回）、群内全量分页搜索，以及 `yunhu://` 应用内链接识别与跳转。
- 图片与视频查看器支持流畅缩放，长按或划选全屏消息可自由复制文本。

### 音视频通话与推流
- 支持私聊与群聊实时音视频通话、屏幕共享、按住说话、扬声器与麦克风切换、通话信号质量提示与全屏放大查看摄像头画面。
- 支持将通话过程录制为本地视频或音频文件，并支持接收本机推流工具（如 OBS）发出的推流画面（RTMP）。

### 联系人、群管理与外观
- 支持好友申请、入群申请审批、彩色群标签、群成员与机器人管理、个人二维码名片以及摄像头与相册扫码识别。
- 支持日间、夜间与跟随系统主题切换，支持自定义主题色、聊天壁纸，以及本机设置与聊天记录的加密备份和恢复。

---

## 平台下载

请前往 [GitHub Releases](https://github.com/html5syt/Yunhugram/releases) 下载对应平台的安装包，下载后可对照同页附带的校验文件（`SHA256SUMS.txt`）核对文件完整性：

| 平台 | 文件格式 | 安装与使用说明 |
| :--- | :--- | :--- |
| **Android** | `.apk` | 按处理器架构分开打包，多数手机选择 `arm64-v8a`，旧款 32 位设备选择 `armeabi-v7a`，模拟器选择 `x86_64`；已使用正式签名，切换调试版与正式版前需先卸载旧版本 |
| **Windows** | `.zip` | 解压到任意文件夹，运行其中的 `yunhugram.exe` |
| **Linux** | `.tar.gz` | 解压后运行目录内的 `yunhugram` 程序 |
| **macOS** | `.zip` | 解压后将 `yunhugram.app` 拖入「应用程序」文件夹 |
| **iOS** | `.zip` | 未签名包，需使用自签名工具或开发者证书签名后方可安装 |

---

## 当前范围说明

- 主页底栏的「社区」与「发现」目前保留入口占位，暂未开放完整功能。
- 云湖暂未公开相关协议的少量功能（如圆形视频、相册分组发送）暂不提供。

---

## 延伸文档

为了保持首页简洁，开发步骤、版本发布与技术参考均单独整理在文档目录中：

- 开发环境与本地运行说明：[docs/development.md](docs/development.md)
- 自动检查与正式签名发布说明：[docs/publishing.md](docs/publishing.md)
- 界面对照与云湖协议参考：[docs/references.md](docs/references.md)

---

## 鸣谢

- 感谢 [DrKLO/Telegram](https://github.com/DrKLO/Telegram)、[telegramdesktop/tdesktop](https://github.com/telegramdesktop/tdesktop) 与 [tdlib/td](https://github.com/tdlib/td) 开源项目提供的界面与架构参考。
- 感谢云湖社区整理的非官方协议资料 [yh-api.yyyyt.top](https://yh-api.yyyyt.top/)。

---

## 开源协议与反馈

本项目遵循 [GPL-2.0-or-later](LICENSE) 开源协议发布。使用中如遇到问题或有功能建议，欢迎在 [GitHub Issues](https://github.com/html5syt/Yunhugram/issues) 提交反馈。
