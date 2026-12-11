# TrollMonitor

A lightweight, system-wide floating monitor for jailbroken iOS.

## First version

- Per-core CPU usage, detected automatically from the running device.
- System RAM usage and physical memory total.
- One-second refresh interval.
- Fixed-width monospaced text to prevent changing digits from shifting the layout.
- No temperature, battery, process list, or other extra features.

## Runtime and compatibility

This is a **jailbreak tweak**, injected into SpringBoard. It is not a TrollStore-only app and does not run system-wide on a stock/non-jailbroken device.

The CPU figures are calculated from per-processor Mach CPU tick deltas. RAM used is an estimate calculated as physical memory minus free, speculative, and purgeable pages. iOS memory accounting has multiple categories, so this value may differ from figures shown by other system tools.

The initial target is arm64/arm64e devices on iOS 14 and later. Actual API access and overlay behavior must be verified on-device; the GitHub build alone cannot prove runtime compatibility.

## Build

Requires Theos and an iOS SDK:

```sh
make package THEOS_PACKAGE_SCHEME=rootless
```

The generated Debian package is placed in `packages/`.

## Install

Install the built rootless package with a compatible jailbreak package manager, then respring. Remove the package from the package manager to uninstall.

## License

MIT
