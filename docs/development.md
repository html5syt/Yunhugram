# 开发与验证说明

## 工具版本

- Flutter 3.44.1，Dart 3.12.1。
- Rust 1.100.0；Android NDK 28.2.13676358。
- Windows 使用 Visual Studio 的 C++ 桌面开发工具与 ATL 组件。
- 仓库保留 Android、Windows、Linux、macOS 与 iOS 工程；本机可直接验证 Android 与 Windows。

```sh
flutter pub get --enforce-lockfile
cargo test --manifest-path rust/Cargo.toml
flutter test
flutter run -d windows
```

Rust 核心库（`yhlib`）通过 Dart 原生资源钩子随应用一起打包，用户无需额外安装动态库。钩子依赖固定为兼容 Flutter 3.44.1 的 `hooks 2.0.2` 与 `native_toolchain_rust 1.0.4+0`。

## 分层结构

- Flutter（`lib/`）负责界面呈现、动画交互、系统分享与本机凭据保存。
- Rust（`rust/`）负责 HTTP、Protobuf、WebSocket、业务状态与本地缓存。
- 两层通过 Dart FFI 采用异步请求、结果与更新队列通信，不在界面线程阻塞等待网络。

## 界面、主题与性能原则

- 界面严格对照 Telegram 原版（移动端对照 DrKLO/Telegram，桌面对照 telegramdesktop/tdesktop），不使用 Material 或 Cupertino 组件库。
- 颜色统一从界面主题按用途读取，默认跟随系统日夜模式，支持切换主题色。
- 会话列表、联系人列表、消息气泡、表情网格、语音波形、浮动日期等高频滚动区域均采用自绘与排版缓存，避免在滚动路径中大量堆叠常规组件。

## 文本编码与操作安全

- 所有源代码与文档统一使用无 BOM 的 UTF-8 编码。
- 在 PowerShell 中向文件或子进程传递中文前，先设置 `$OutputEncoding` 与 `[Console]::OutputEncoding` 为 UTF-8，避免写入乱码。
- 禁止使用通配符批量删除文件。

## 待补全与协议限制说明

以下内容因云湖接口限制或排期暂未完成，代码中均已标注：

- 社区与发现：暂不在当前开发范围内，主页底栏保留占位入口。
- 圆形视频与相册分组发送：云湖尚未公开相关协议，不做猜测实现。
- 群看板 A2UI 形式：现有云湖协议仅返回文本、Markdown 与 HTML 看板，暂未拿到真实 A2UI 看板样本；确认后复用聊天卡片渲染模块。
- 模型备案公示入口：原客户端链接待核实后再添加至「关于云湖」。
