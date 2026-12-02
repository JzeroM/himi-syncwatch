# AI 翻译字幕（ai_caption）第三方声明

本模块的以下设计与实现参考了 [KorenKrita/simul-subtitle](https://github.com/KorenKrita/simul-subtitle)
（MIT License, Copyright (c) 2026 KorenKrita）：

- `asr/asr_segmenter.dart`：语音分段语义移植自 `core/Segmenter.kt`
  （草稿节奏 / 静音定稿 / 最长停顿强切 / 预卷不丢采样；砍掉 judged
  hold 机制，取纯 VAD 主线行为）。
- `ai_caption_settings.dart`：字幕配色 7 套五色一体预设（id/色值）、
  目标语言自填（`custom:` 语义）；B 站 Index 免费翻译接口配置
  （`docs/translation.md`）。
- `asr/asr_caption_controller.dart` / `asr_caption_builder.dart`：
  草稿/定稿双态显示语义（草稿灰/定稿白 +「AI 听译」标注）。

其余（BYOK 翻译客户端、自动路由、合并字幕构建、显示通道）为本项目自写，
仅抄设计语义。

MIT License 文本：

```
MIT License

Copyright (c) 2026 KorenKrita

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
