// 700：WASAPI loopback 采集实现（详见头文件注释）。
#include "wasapi_loopback.h"

#include <Audioclient.h>
#include <MMDeviceAPI.h>
#include <mmreg.h>

#include <QDebug>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace {

constexpr int kTargetRate = 16000;
constexpr int kBatchSamples = 1024; // ~64ms 一批

template <typename T>
void comRelease(T*& p) {
    if (p) {
        p->Release();
        p = nullptr;
    }
}

} // namespace

WasapiLoopbackCapture::~WasapiLoopbackCapture() {
    stop();
}

void WasapiLoopbackCapture::start(FrameCallback cb) {
    stop();
    cb_ = std::move(cb);
    running_ = true;
    worker_ = std::thread([this] { run(); });
}

void WasapiLoopbackCapture::stop() {
    running_ = false;
    if (worker_.joinable()) {
        worker_.join();
    }
}

void WasapiLoopbackCapture::run() {
    // 工作线程自带 COM（MULTITHREADED）。
    HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool comOk = SUCCEEDED(hr);
    if (!comOk && hr != RPC_E_CHANGED_MODE) {
        qWarning() << "[asr] COM 初始化失败" << hr;
        return;
    }

    IMMDeviceEnumerator* enumerator = nullptr;
    IMMDevice* device = nullptr;
    IAudioClient* client = nullptr;
    IAudioCaptureClient* capture = nullptr;
    WAVEFORMATEX* mix = nullptr;

    hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                          CLSCTX_ALL, __uuidof(IMMDeviceEnumerator),
                          reinterpret_cast<void**>(&enumerator));
    if (FAILED(hr)) {
        qWarning() << "[asr] MMDeviceEnumerator 创建失败" << hr;
        goto done;
    }
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
    if (FAILED(hr)) {
        qWarning() << "[asr] 默认渲染端点获取失败" << hr;
        goto done;
    }
    hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                          reinterpret_cast<void**>(&client));
    if (FAILED(hr)) {
        qWarning() << "[asr] IAudioClient 激活失败" << hr;
        goto done;
    }
    hr = client->GetMixFormat(&mix);
    if (FAILED(hr) || mix == nullptr) {
        qWarning() << "[asr] GetMixFormat 失败" << hr;
        goto done;
    }
    {
        // loopback：0.25s 缓冲、周期 0（事件驱动不可用于 loopback）。
        const REFERENCE_TIME buf = 2500000; // 250ms（100ns 单位）
        hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                                AUDCLNT_STREAMFLAGS_LOOPBACK, buf, 0,
                                mix, nullptr);
        if (FAILED(hr)) {
            qWarning() << "[asr] IAudioClient::Initialize 失败" << hr;
            goto done;
        }
        hr = client->GetService(__uuidof(IAudioCaptureClient),
                                reinterpret_cast<void**>(&capture));
        if (FAILED(hr)) {
            qWarning() << "[asr] IAudioCaptureClient 获取失败" << hr;
            goto done;
        }
        hr = client->Start();
        if (FAILED(hr)) {
            qWarning() << "[asr] 采集启动失败" << hr;
            goto done;
        }

        const int srcRate = static_cast<int>(mix->nSamplesPerSec);
        const int channels = static_cast<int>(mix->nChannels);
        // mix 格式：float32 或 pcm16（位深判定；EXTENSIBLE 看 wBitsPerSample）。
        const bool isFloat =
            (mix->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) ||
            (mix->wFormatTag == WAVE_FORMAT_EXTENSIBLE &&
             mix->wBitsPerSample == 32);
        const double step =
            static_cast<double>(srcRate) / static_cast<double>(kTargetRate);

        std::vector<float> resampleRest; // 重采样相位留存
        double phase = 0.0;
        std::vector<float> mono;
        std::vector<float> batch;
        batch.reserve(kBatchSamples);

        while (running_.load()) {
            UINT32 packet = 0;
            if (FAILED(capture->GetNextPacketSize(&packet))) break;
            if (packet == 0) {
                Sleep(10);
                continue;
            }
            for (UINT32 p = 0; p < packet && running_.load(); ++p) {
                BYTE* data = nullptr;
                UINT32 frames = 0;
                DWORD flags = 0;
                hr = capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr);
                if (FAILED(hr)) break;
                // 下混单声道（静音帧 flags & AUDCLNT_BUFFERFLAGS_SILENT）。
                mono.clear();
                if (data == nullptr || (flags & AUDCLNT_BUFFERFLAGS_SILENT)) {
                    mono.assign(frames, 0.0f);
                } else {
                    mono.reserve(frames);
                    for (UINT32 i = 0; i < frames; ++i) {
                        float sum = 0.0f;
                        for (int c = 0; c < channels; ++c) {
                            if (isFloat) {
                                const float* fp =
                                    reinterpret_cast<const float*>(data);
                                sum += fp[i * channels + c];
                            } else {
                                const short* sp =
                                    reinterpret_cast<const short*>(data);
                                sum += sp[i * channels + c] / 32768.0f;
                            }
                        }
                        mono.push_back(sum / static_cast<float>(channels));
                    }
                }
                capture->ReleaseBuffer(frames);

                // 线性重采样 → 目标采样率（ASR 对 SRC 不敏感，够用）。
                resampleRest.insert(resampleRest.end(), mono.begin(),
                                    mono.end());
                while (resampleRest.size() >= 2 &&
                       phase < static_cast<double>(resampleRest.size() - 1)) {
                    const size_t i0 = static_cast<size_t>(phase);
                    const float frac =
                        static_cast<float>(phase - static_cast<double>(i0));
                    const float v0 = resampleRest[i0];
                    const float v1 = resampleRest[i0 + 1];
                    batch.push_back(v0 + (v1 - v0) * frac);
                    phase += step;
                    if (batch.size() >= kBatchSamples) {
                        if (cb_) cb_(batch);
                        batch.clear();
                    }
                }
                // 保留末采样作插值锚点，其余丢弃；相位同步平移
                //（消费到 phase >= size-1 才出循环，故减 size-1 后
                // 新相位落在 [0, step)）。
                if (resampleRest.size() > 1) {
                    const float anchor =
                        resampleRest[resampleRest.size() - 1];
                    phase -= static_cast<double>(resampleRest.size() - 1);
                    resampleRest.assign(1, anchor);
                    if (phase < 0.0) phase = 0.0;
                }
            }
        }
        client->Stop();
    }

done:
    if (mix) CoTaskMemFree(mix);
    comRelease(capture);
    comRelease(client);
    comRelease(device);
    comRelease(enumerator);
    if (comOk) CoUninitialize();
}
