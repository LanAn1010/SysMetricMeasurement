# MetricMeasurement

MetricMeasurement is a CocoaTop-inspired process monitor for iPhone. It displays live device-wide CPU and RAM usage alongside process snapshots from performance traces. [CocoaTop](https://github.com/D0m0/CocoaTop)

## Features

- See overall CPU usage and used RAM update about once a second while the process list is in the foreground. Used RAM is total physical RAM minus the kernel's free-memory reading.
- Sort the process table by command, PID, thread count, or memory footprint. Search by name, PID, or executable path.
- Inspect captured memory, CPU time, thread states, and I/O counters. Refresh a detail view to capture a newer snapshot and request live metrics for that process.
- Share the latest trace from the process list menu.

## Build and run

1. Open `MetricMeasurementiOSPoC.xcodeproj` in Xcode.
2. Select your development team under **Signing & Capabilities** for the app target.
3. Select a connected iPhone and run the `MetricMeasurementiOSPoC` scheme.

The deployment target is iOS 26.0. Trace collection uses private iOS interfaces. Capture and live CPU, memory, disk, and network samples depend on OS support and device permissions.
