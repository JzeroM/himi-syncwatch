// 700：AI 听译音频采集（Windows）——WASAPI loopback 系统混音。
//
// 默认渲染端点 loopback 采集 → 下混单声道 + 线性重采样 16 kHz →
// 1024 采样一批回调（Dart 侧 FrameSlicer 切 512 帧）。工作线程跑
// COM/采集循环；回调线程安全由调用方负责（管道回发走 QueuedConnection）。
#pragma once

#include <atomic>
#include <functional>
#include <thread>
#include <vector>

class WasapiLoopbackCapture {
public:
    using FrameCallback = std::function<void(const std::vector<float>&)>;

    WasapiLoopbackCapture() = default;
    ~WasapiLoopbackCapture();

    WasapiLoopbackCapture(const WasapiLoopbackCapture&) = delete;
    WasapiLoopbackCapture& operator=(const WasapiLoopbackCapture&) = delete;

    /// 开始采集（已开则先停再开）。
    void start(FrameCallback cb);

    void stop();

    bool running() const { return running_.load(); }

private:
    void run();

    std::thread worker_;
    std::atomic<bool> running_{false};
    FrameCallback cb_;
};
