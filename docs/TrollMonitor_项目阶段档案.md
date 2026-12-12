# TrollMonitor 项目阶段档案

**记录日期：** 2026-12-12  
**仓库：** https://github.com/LostControled/TrollMonitor  
**主线：** `main`（唯一开发与发布主线）  
**最新 HUD 修改：** `7c7d9643a86d0e6e0403bacb80f572cb415ac592`  
**最近构建：** GitHub Actions run [48925192133](https://github.com/LostControled/TrollMonitor/actions/runs/48925192133)，结果 success。

## 1. 项目定位

TrollMonitor 是面向 iOS / iPadOS 的系统级悬浮监控实验项目。项目仅通过 TrollStore 分发和启动 HUD，在不依赖越狱环境的前提下验证系统级悬浮显示能力。

当前 XcodeGen 工程配置：
- App：TrollMonitor
- Bundle ID：`com.lostcontroled.trollmonitor`
- 版本：`0.1.0`，Build `1`
- 最低部署版本：iOS 15.0
- 目标设备：iPhone / iPad（设备族 1、2）
- 构建：XcodeGen 生成工程，GitHub Actions macOS 15 runner 编译并打包 TrollStore TIPA。

仓库中曾存在早期 Theos/rootless 构建工作流；现已移除非 TrollStore 构建工作流，`main` 是唯一主线，唯一正式构建目标为 TrollStore TIPA。

## 2. 当前界面效果

效果参考为用户于 2026-12-12 提供的 iPad 横屏截图。截图显示顶部悬浮 HUD 与设置界面。截图已缩小后归档于本目录：

![TrollMonitor iPad HUD 效果图](效果图_2026-12-12.webp)

截图中的开关状态：
- 显示 CPU 各核心占用：ON
- 显示内存占用：ON
- 网速仅显示下载：OFF（显示下载与上传）
- 实时反色（跟随屏幕背景）：ON
- 文字下方淡色背景：ON

截图可见 CPU 核心占用、RAM、下载/上传速率和帧率数值。该图用于记录当时的界面状态，不代表所有边界情况均已验收。

## 3. 功能清单

### 3.1 HUD 监控信息
- 显示 CPU 各核心占用率，核心数量按设备运行时返回。
- 显示 RAM 使用量与物理内存总量。
- 显示网络下载、上传速率；可切换为仅显示下载。
- 显示 FPS 数值，不显示 FPS 后缀。
- 监控数据约每秒刷新。
- HUD 使用等宽粗体；网络速率字段采用固定宽度，减少数值变化引起的水平抖动。

### 3.2 外观
- 实时反色：通过背景采样 / 滤镜路径实现随屏幕背景变化的反色效果。
- 文字下方淡色背景：独立开关，目标为仅在实际文字段下方绘制底影。
- HUD 外层容器保持透明，不铺整块背景。
- 各行文字分开绘制底影；最新代码进一步按连续非空白字符段绘制，空格及空白区域不应出现底影。
- 已移除启动诊断状态文本。

### 3.3 设置与位置控制
- CPU 各核心占用显示开关。
- RAM 显示开关。
- 网速仅显示下载开关。
- 实时反色开关。
- 文字下方淡色背景开关。
- 通过上、下、左、右方向按钮调整悬浮窗位置。
- 启动 / 关闭悬浮监控。

### 3.4 触摸与方向
- HUD 窗口实现非 key window、禁用交互和 hit-test 透传等处理，目标是不拦截底层应用触摸。
- 位置调整采用方向按钮，不依赖 HUD 本身拖动。
- 源码接入系统方向观察和 HUD 旋转逻辑，以适配横竖屏。

**验收边界：** 触摸透传、横竖屏切换、位置边界及不同应用叠加场景仍需在目标设备上逐项复测。

## 4. 关键实现

| 模块 | 实现 |
|---|---|
| CPU | Mach `host_processor_info` 读取各核心 CPU tick，通过相邻采样差值计算占用率 |
| RAM | `host_statistics64` 获取 VM 统计，按物理内存减去 free / speculative / purgeable 页估算已用内存 |
| 网络 | 读取接口统计计数，按采样间隔计算下载 / 上传字节速率 |
| FPS | 通过运行时符号 `CARenderServerGetDirtyFrameCount` 获取帧计数差值 |
| 反色 | `HUDBackdropLabel`、`HUDBackdropView`、`CATextLayer` 遮罩及运行时 `CAFilter` |
| 设置同步 | `NSUserDefaults` 保存选项，通过 Darwin notify 状态同步给 HUD 进程 |
| HUD | 独立 HUD window / controller，使用系统窗口 hosting 相关 API |
| 位置 | 方向键步进调整，保存归一化 X/Y 坐标 |

部分窗口、滤镜、方向观察和帧计数能力依赖 iOS 私有 API / 私有运行时符号，可能随系统版本变化，存在兼容性与稳定性风险。

## 5. 修改过程

以下按 Git 提交时间（UTC）整理：

| 时间 | 提交 | 修改 |
|---|---|---|
| 02:11 | `28ab4c16a2` | 增加 HUD 触摸透传配置 |
| 02:13 | `14a28c8b54` | 设置界面改为 TrollSpeed 风格选项卡 |
| 02:28–02:29 | `a927c9a39d`、`12225e0134` | 位置改用方向按钮，增加仅下载显示选项 |
| 02:29–02:50 | `2e4ede22ab` 至 `4b305662fb` | 多轮处理 HUD 触摸透传、窗口不接收触摸、扩大位置调整范围 |
| 02:54–02:57 | `8fea98ecfc` 至 `acb95406c1` | 移植 TrollSpeed 风格实时反色，接入设置状态并动态创建 CAFilter |
| 02:59 | `80c02e9c91` | 调整 HUD 背景效果 |
| 03:00 | `9fe3d9531f` | 固定网速字段宽度，移除 FPS 后缀，减少布局抖动 |
| 03:08 | `6912aac53d` | HUD 字体改为等宽粗体 |
| 03:09 | `69cc6f3c0c` | 修复反色模式下纯文本更新未同步遮罩导致文字消失的问题 |
| 03:14 | `74f93710b2`、`ee8b7d5d34` | 去除整块背景，改为文字局部淡色背景 |
| 03:21–03:22 | `5477d6f932` 至 `762fb24e94` | 增加文字背景开关、修复多行背景绘制、移除启动诊断输出 |
| 03:27 | `0d6281bc78` | 按连续非空白文字段绘制底影，空格及尾部空白不纳入背景 |
| 03:47 | `7c7d9643a8` | HUD 面板改为固定左边缘锚定；CPU 数值增宽时只向右扩展，避免 100% 等宽值将整个界面向左顶移 |
| 05:03 | `0b21328ad3` | CPU 核心占用数值去掉个位数前导 0，并移除百分号，例如 `C0 07%` 改为 `C0 7` |

### 关键问题与修复脉络

1. **反色开启后 HUD 文字消失：** 普通文本通过 `setText:` 更新，但反色遮罩未同步。后续同步文本、字体和布局尺寸，并加入滤镜 fallback。用户此前反馈反色效果正常。
2. **网速变化导致 HUD 横向抖动：** 网速字段改为固定宽度，移除 FPS 后缀。
3. **整块背景过重：** 改为透明 HUD 容器，仅在文字下方绘制淡色底影。
4. **只有第一行出现底影：** 修复真实换行符分行逻辑，逐行绘制。
5. **空格也出现底影：** 最新提交将每行拆分为连续非空白文字段，分别绘制底影。
6. **触摸被 HUD 阻挡、拖动定位不可靠：** 改用方向键定位，并增加窗口触摸透传处理。

## 6. 最新修改与构建记录

- 最新 HUD 修改：`7c7d9643a86d0e6e0403bacb80f572cb415ac592`
- 修改内容：面板左边缘固定锚定；当 CPU 百分比从两位数变为 `100%`、文字宽度增加时，面板向右扩展，不再把整个 HUD 向左推移。
- 位置控制：保留方向按钮，仍需在设备上确认调整位置与屏幕边界行为。
- 最新 HUD 代码提交 `7c7d9643a86d0e6e0403bacb80f572cb415ac592` 对应的 TIPA 构建：[Actions 48927076475](https://github.com/LostControled/TrollMonitor/actions/runs/48927076475)，结果 **success**。
- 收敛为唯一 TrollStore 工作流后的验证构建：[Actions 48927300976](https://github.com/LostControled/TrollMonitor/actions/runs/48927300976)，归档更新时仍在执行 Xcode Build，尚无最终结论。
- 唯一构建产物目标：`TrollMonitor-unsigned.tipa`，Actions artifact 名称为 `TrollMonitor-TrollStore-TIPA`。
- Artifact 为临时文件，按 Actions 保留策略过期。

### 构建流程收敛

- 删除 `.github/workflows/build.yml`，不再生成 Theos/rootless `.deb` 普通构建产物。
- `.github/workflows/build-trollstore.yml` 仅监听 `main`，保留手动触发入口。
- 后续提交统一在 `main` 上进行，构建只生成 TrollStore TIPA，不再出现含义模糊的普通配置构建。

## 7. 当前状态与待验证

### 有代码和构建证据
- CPU 多核心、RAM、网络速率监控逻辑已实现。
- FPS 显示路径已接入。
- 实时反色遮罩同步问题已有修复提交，且用户此前反馈反色效果正常。
- 文字背景开关、多行绘制和非空白文字段绘制已提交。
- 最新提交对应的 TrollStore TIPA 构建成功。

### 仍需设备验收
- 最新底影是否在所有行和不同文本长度下严格贴合文字。
- 空格、缩进和固定宽度尾部空白是否完全透明。
- 反色与文字底影同时开启时的可读性。
- 不同应用中 HUD 是否始终不拦截底层触摸。
- 横竖屏切换、刘海 / 安全区、不同分辨率和位置边界。
- 私有 API 在目标 iOS 版本上的稳定性、耗电和长期运行情况。
- CPU / RAM 数值与系统工具之间的误差。

## 8. 阶段结论

TrollMonitor 已形成可构建的 TrollStore TIPA 工程，具备 CPU、RAM、网络与帧率监控显示，以及 HUD 外观、显示选项和位置控制。当前阶段重点已从基础悬浮显示转向外观精修和系统交互可靠性。

**状态基准：** 最新 CPU 显示格式修改提交 `0b21328ad329d49e08194e1480b67d0f4fccd32d`。CPU 核心值现不补前导零、不显示百分号；本次提交触发的 TrollStore TIPA 构建需以 Actions 最终结果为准。项目唯一分发方式为 TrollStore TIPA。
