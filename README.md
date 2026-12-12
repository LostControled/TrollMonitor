<div align="center">

# TrollMonitor

<img src="https://upload.wikimedia.org/wikipedia/commons/thumb/d/df/Orange_tabby_cat_closeup.jpg/512px-Orange_tabby_cat_closeup.jpg" width="160" alt="哈基米猫图标">

**iOS / iPadOS TrollStore system HUD monitor**

[项目阶段档案](docs/TrollMonitor_项目阶段档案.md) · [Actions 构建](https://github.com/LostControled/TrollMonitor/actions)

</div>

TrollMonitor is an experimental system-wide floating monitor for iOS/iPadOS, distributed as a TrollStore TIPA. It displays per-core CPU usage, RAM usage, network throughput and an FPS counter in a compact HUD.

> Compatibility note: the project relies on private iOS APIs and runtime symbols for parts of its system overlay, live inversion and frame-count functionality. Successful compilation does not guarantee compatibility across iOS versions or devices. Install and validate on a test device.

## Current features

- Per-core CPU utilization, displayed without leading zeroes or a percent sign.
- RAM used / physical memory total.
- Network download and upload rates, with a download-only option.
- FPS counter.
- Fixed-width monospaced bold text to reduce layout jitter.
- Live background inversion.
- Optional subtle backing beneath visible text only; whitespace should remain transparent.
- HUD position adjustment through directional controls.
- Display toggles for CPU, RAM, network mode, inversion and text backing.
- Touch pass-through behavior intended to avoid blocking the underlying app.

## Build and distribution

The `main` branch is the sole development and release line. The only supported distribution target is a TrollStore TIPA; the non-TrollStore / rootless package workflow has been removed.

Latest HUD code change:
- Commit: `7c7d9643a86d0e6e0403bacb80f572cb415ac592`
- Change: anchor the HUD panel to a fixed left edge so wider CPU values (for example, 100%) expand to the right rather than shifting the entire HUD left.
- Workflow: [TrollStore TIPA build](https://github.com/LostControled/TrollMonitor/actions/workflows/build-trollstore.yml)
- The fixed-left code revision built successfully as a TrollStore TIPA in [Actions run 48927076475](https://github.com/LostControled/TrollMonitor/actions/runs/48927076475). The consolidated single-workflow verification run is [48927300976](https://github.com/LostControled/TrollMonitor/actions/runs/48927300976) and is still running.

Only the TrollStore TIPA workflow remains. Its artifact is temporary and expires according to GitHub Actions retention.

## Project documentation

See [TrollMonitor 项目阶段档案](docs/TrollMonitor_项目阶段档案.md) for the current UI reference, feature inventory, implementation notes, change history, build record and remaining device-validation items.

## Icon image credit

The orange tabby cat photo is from Wikimedia Commons: [Orange tabby cat closeup.jpg](https://commons.wikimedia.org/wiki/File:Orange_tabby_cat_closeup.jpg), by Miscellaneous contributor, dedicated under **CC0 1.0**. It is used as a cat-themed “哈基米” mascot; it is not represented as an official meme image.

## License

MIT
