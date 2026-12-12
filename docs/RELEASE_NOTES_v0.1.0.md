# TrollMonitor v0.1.0 — Initial TrollStore HUD Preview

> Preview release. System-wide HUD behavior and private API compatibility must be validated on the target device and iOS version.

## Highlights

- System-wide floating HUD for per-core CPU usage and RAM usage.
- Network download and upload throughput display, with a download-only mode.
- FPS numeric readout.
- Fixed-width monospaced bold typography to reduce layout jitter.
- Live background inversion option.
- Optional subtle text backing, intended to render only beneath visible text and leave whitespace transparent.
- CPU, RAM, network mode, inversion and text-backing settings.
- Directional HUD position controls.
- TrollStore TIPA packaging through GitHub Actions.

## Build

- Source branch: `trollstore-hud`
- Source commit: `0d6281bc78ad0a570cf73a85db6a072953959149`
- Successful workflow: [Actions run 48925192133](https://github.com/LostControled/TrollMonitor/actions/runs/48925192133)
- Workflow artifact: `TrollMonitor-TrollStore-TIPA` (temporary Actions artifact; it is not a permanent Release asset).

## Known limitations / validation

- Some overlay, inversion, orientation and frame-count features depend on private iOS APIs or runtime symbols.
- Successful compilation and packaging do not guarantee runtime compatibility on every iOS version or device.
- Validate touch pass-through, orientation changes, HUD positioning, CPU/RAM accuracy, and long-running stability.
- The latest text-backing refinement (skip whitespace and draw only under non-whitespace text runs) still requires on-device verification.

## Source and issue tracking

See [the project stage archive](TrollMonitor_项目阶段档案.md) for the implementation notes, change history, screenshot and validation checklist.
