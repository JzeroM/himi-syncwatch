# library-cover-studio 设计来源声明

HIMI「媒体库封面工作室」（`lib/services/cover_studio/`）的模板布局参数
**译制**自下述项目的七套内置默认模板（画布图元坐标/尺寸/圆角/旋转/阴影/
透明度与「海报占位 + 主副标题变量」合成语义）：

- Source: https://github.com/HappyQuQu/library-cover-studio
- Path: `backend/src/template/defaults/`
- Copyright (c) 2025 HappyQuQu — MIT License（README「许可证」节声明）

## vendor 文件（原版 JSON，756 起）

`assets/cover_templates/` 的 7 套内置模板 + `manifest.json` 为该项目
`backend/src/template/defaults/` **原版文件逐字节拷贝**（MIT）：
soft-fan / upright-wall / tilted-wall / diagonal-hero / centered-title /
stacked-cards / backdrop-strip。同目录的 7 张 `*.jpg` 为官方模板示例图
（`previewFile`，759 起 vendor，模板选择卡展示用）。渲染走本项目自写的
Fabric 图元执行器（含官方 `textVar` 标题位语义），不含上游源码。

## 说明

- **未复制任何源码文件**：渲染器、模板模型、采样器、上传器与全部 UI 均为
  Flutter/Dart 自写实现；模板 JSON 为数据文件（MIT 允许再分发，保留本声明）。
- 社区模板商店（library-cover-store，MIT）同样数据驱动：浏览/导入的
  template.json 与其 `textVar` 标记语义与官方应用同构。
- 该项目以 MIT 发布（README 声明），衍生设计参数可自由使用（保留本声明）。
