# 开发与验证

## 固定工具版本

- Flutter 3.44.1，Dart 3.12.1。
- Rust 1.100.0；Android NDK 28.2.13676358。
- Windows 使用 Visual Studio 的 C++ 桌面开发工具。
- Android、Windows、Linux、macOS、iOS 均保留 Flutter 平台工程；本机直接验证 Android 与 Windows，Apple 平台需 macOS。

```sh
flutter pub get --enforce-lockfile
cargo test --manifest-path rust/Cargo.toml
flutter test
flutter run -d windows
```

Rust 通过 Dart 原生资源构建钩子生成并随应用打包，不要求用户另行安装动态库。Rust 标准库目标在工具链文件中明确列出，以满足构建钩子的校验；首次使用会下载这些目标。钩子依赖固定为兼容 Flutter 3.44.1 的 hooks 2.0.2 与 native_toolchain_rust 1.0.4+0，避免新版依赖要求更高的 Flutter 内置 meta 版本。

## 架构

Flutter 只负责界面、系统分享与安全凭据保存；Rust 负责 HTTP、Protobuf、WebSocket、业务状态、缓存。Dart FFI 采用类似 TDLib 的异步请求／结果／更新队列，不在界面线程等待网络。具体命令随功能实现扩充，不直接复用 Telegram 网络协议。

## 文本编码

所有手写文本使用 UTF-8。PowerShell 执行读写前设置 `[Console]::OutputEncoding` 与 `$OutputEncoding` 为 UTF-8，读取显式指定 `-Encoding UTF8`，写入使用无 BOM 的 UTF-8；不要在不同 shell 之间拼接文件删除／移动命令。

本机 Rust 安装在非默认目录。构建钩子的环境过滤会令 rustup 使用用户默认目录；本次搭建以明确版本目录的链接复用已有 1.100.0 工具链，未更换全局默认工具链。中断生成的不完整目录已改名保留，没有执行文件删除。

## 工作进度

1. 开发环境已完成，Rust 编译器复用本机现有安装，没有保留第二份完整编译器。
2. 登录／手机号注册已实现，包含邮箱密码登录、两类人机验证码、短信冷却、稳定设备标识、系统安全存储、失效会话与网络重试。
3. 主页已实现五个入口、对话列表、全局对象搜索、个人资料、设置、机器人创建与基础文本聊天。联系人已实现三组独立折叠、名称排序、好友／群聊／机器人添加申请、微信／QQ 邀请。
4. GitHub 工作流已编写并通过 actionlint 检查，公开仓库与 v0.1.0 正在发布。

## 已执行检查

- Rust 10 项单元检查通过：注册字段、人机验证码字段、Protobuf 标签、账号缓存隔离、MD5 未变化语义、C ABI 无效输入。
- Dart／Flutter 8 项检查通过：原生库载入、异步错误返回和关闭、真实滑动验证码读取、登录状态切换、注册校验、语言文本一致性、移动端布局和验证码位移转换。
- 真实验证码检查经由 Rust HTTP 与 Dart FFI 完成，不发送短信，不使用账号凭据。
- 尚未实际登录／注册账号，不能把静态请求字段验证等同于账号流程验证。

## 后续范围

- 主页和联系人按 prompt-login-homepage-myself.md 实现。
- 社区、发现、完整个人资料编辑、二维码扫描按分阶段要求保留明确占位。
- GitHub 发布后，Android 正式签名使用仓库 Secrets，绝不使用调试密钥替代正式签名。

## 已明确预留的聊天范围

文字发送和历史翻页已实现；媒体渲染、富文本渲染、自定义壁纸、消息编辑／撤回操作和完整机器人管理留给独立聊天阶段。不能显示的消息保留一行明确提示，已经撤回的消息不显示原文。机器人创建目前支持名称、介绍、头像链接和私有设置，尚不提供本机图片上传。

## 邀请行为

邀请链接由云湖客户端分享接口创建。Android 优先交给微信或 QQ 的系统分享入口；目标版本不支持文本分享时，复制链接后打开目标应用，并明确提示用户自行发送。其他平台使用系统分享面板，不可用时复制链接。未安装目标应用会明确报告，绝不假报已发送。

联系人不读取设备通讯录，不伪造在线状态，不提供云湖没有的最近通话。添加申请成功不等于对方已同意。好友申请处理、删除好友和邀请码深链接处理留给后续联系人扩展。

Windows 的安全存储插件需要 Visual Studio ATL。本机已仅补齐该组件，Windows 调试版本已成功生成。

## 本轮界面验证

按 [项目提示](../prompts/base/prompt-init.md) 只运行受影响的检查。列表行和消息气泡共用直接绘制的组件，文字在内容或尺寸变化时排版，图片解码完成只请求重绘；历史翻页与新消息刷新按顺序合并。壁纸的默认渐变按原版八个相位循环，当前会话出现新的本人消息时在 500 毫秒内换色。首次读取、历史翻页、收到别人发来的消息和普通滚动不触发换色；关闭系统动画时保持静止。这里只验证行为和布局约束，不用自动测试代替截图或性能采样。

```sh
flutter analyze --no-pub
flutter test --no-pub test/painting_test.dart test/home_widget_test.dart test/auth_test.dart test/home_model_test.dart test/contacts_test.dart test/message_controller_test.dart
```

对照和测量尚未完成：底栏目前只有模糊与纯色版本，没有液态折射和边缘描光；壁纸换色与图案混合尚未在真机上对照；个人资料缺少滚动折叠；桌面联系人、菜单与若干转场未逐项验收。原版用 `GlassSourceRenderNode` 录制底层内容，再用 `liquid_glass_shader.agsl` 做折射；Flutter 只有启用 Impeller 绘制后端时才能用 `ImageFilter.shader` 读取滤镜下方的画面。需要确认各平台的绘制后端和回退方式，再在匹配 Telegram 版本、平台、分辨率、设备像素比、字体缩放、语言、主题和数据的条件下，截取登录、对话、联系人、搜索、资料、设置和聊天页面做像素差分。再用性能模式分别记录滚动、翻页、搜索输入、切页的界面和绘制帧耗时，按设备刷新率检查超时帧。本轮没有连接 Android 设备，也没有使用账号实际登录、注册或发短信。

## 此前检查记录

- Flutter／Dart 15 项自动检查通过，含安全存储写入顺序与失败重试。
- Rust 11 项核心检查通过，Clippy 无警告。
- 发布条件 4 项检查通过，普通提交不误触发正式发布，tag 与提交元数据可识别。
- Windows 和 Android 调试版本均已生成；Android 关闭跨磁盘 Kotlin 增量缓存后检查通过。
- 不删除增量缓存：Windows 跨磁盘 Kotlin 路径问题通过关闭相关增量缓存解决。

首次使用的术语：Dart FFI 是跨语言调用接口；Protobuf 是云湖使用的数据格式；MD5 是用于识别列表是否变化的摘要；CI 是自动检查和生成安装包的流程。命令、接口字段、文件名与工具名保留原文。

公开仓库的依赖记录统一使用 pub.dev，包版本和 SHA-256 校验值保持不变。本机如使用镜像，在更新依赖记录或验证 CI 时临时设置 PUB_HOSTED_URL=https://pub.dev；不修改全局工具配置。
