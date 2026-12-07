<p align="center">
  <img src="Design/README-AppIcon.png" alt="MetricMeasurement 应用图标" width="160" height="160">
</p>

# MetricMeasurement

MetricMeasurement 是一款受 CocoaTop 启发的 iPhone 进程监视器，可显示设备整体 CPU 和内存的实时用量，以及从性能跟踪中获取的进程快照。[CocoaTop](https://github.com/D0m0/CocoaTop)

> 本仓库是上游项目 [abooodix0/SysMetricMeasurement](https://github.com/abooodix0/SysMetricMeasurement) 的 Fork 汉化版，界面字符串已翻译为简体中文，功能与上游保持一致。

**适用于 iOS 26.0 至 iOS 27.2.1。**

## 功能

- 进程列表在前台时，每秒左右刷新一次整体 CPU 用量和已用内存。已用内存 = 物理内存总量 − 内核空闲内存读数。
- 按命令行、PID、线程数或内存占用对进程表排序；按名称、PID 或可执行文件路径搜索。
- 查看已捕获进程的内存、CPU 时间、线程状态和 I/O 计数器；刷新详情页可获取更新的快照，并为该进程请求实时指标。
- 从进程列表菜单分享最新跟踪。

## 构建与运行

1. 在 Xcode 中打开 `MetricMeasurementiOSPoC.xcodeproj`。
2. 在 **Signing & Capabilities** 中为 App 目标选择你的开发团队。
3. 选择已连接的 iPhone，运行 `MetricMeasurementiOSPoC` scheme。

<p align="center">
  <img src="Design/AppScreenshotHero.png" alt="在 iPhone 上运行的 MetricMeasurement" width="800">
</p>
