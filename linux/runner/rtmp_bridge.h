#ifndef RUNNER_LINUX_RTMP_BRIDGE_H_
#define RUNNER_LINUX_RTMP_BRIDGE_H_

#include <flutter_linux/flutter_linux.h>

// 在 Linux 端注册 yunhugram/live_native 通道，实现 RTMP 直通 libwebrtc 自定义轨道。
void RegisterLinuxRtmpBridge(FlPluginRegistry* registry);
void ShutdownLinuxRtmpBridge();

#endif  // RUNNER_LINUX_RTMP_BRIDGE_H_
