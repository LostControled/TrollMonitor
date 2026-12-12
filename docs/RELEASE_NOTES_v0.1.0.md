# TrollMonitor v0.1.0 — Initial TrollStore HUD Preview

> Preview release. System-wide HUD behavior and private API compatibility must be validated on the target device and iOS version.

## Highlights

- System-wide floating HUD for per-core CPU usage and RAM usage. CPU core values omit leading zeroes and the percent sign (for example, `C0 7` rather than `C0 07%`).
- Network download and upload throughput display, with a download-only mode.
- FPS numeric readout.
- Fixed-width monospaced bold typography to reduce layout jitter.
- Live background inversion option.
- Optional subtle text backing, intended to render only beneath visible text and leave whitespace transparent.
- CPU, RAM, network mode, inversion and text-backing settings.
- Directional HUD position controls.
- TrollStore TIPA is the only supported build and distribution target.

## Build

- Main branch: `main` (sole development line)
- Latest HUD change: `7c7d9643a86d0e6e0403bacb80f572cb415ac592`
- Change: the HUD panel is anchored to its left edge; wider values such as `100%` expand to the right without shifting the panel left.
- Only workflow: [Build TrollMonitor TrollStore TIPA](https://github.com/LostControled/TrollMonitor/actions/workflows/build-trollstore.yml)
- Current build run for the fixed-left change: [48927076475](https://github.com/LostControled/TrollMonitor/actions/runs/48927076475). Its final result must be checked before treating this revision as build-verified.
- Artifact: `TrollMonitor-TrollStore-TIPA` (temporary Actions artifact, not a permanent Release asset).

## Build policy

The repository now has a single `main` branch workflow that builds TrollStore TIPA only. The separate standard/rootless `.deb` workflow has been removed. No App Store, enterprise-signing, or ordinary signed IPA distribution is targeted.

## Known limitations / validation

- Some overlay, inversion, orientation and frame-count features depend on private iOS APIs or runtime symbols.
- Successful compilation and packaging do not guarantee runtime compatibility on every iOS version or device.
- Validate touch pass-through, orientation changes, HUD positioning, CPU/RAM accuracy, and long-running stability.
- The latest text-backing refinement (skip whitespace and draw only under non-whitespace text runs) still requires on-device verification.

## Source and issue tracking

See [the project stage archive](TrollMonitor_项目阶段档案.md) for the implementation notes, change history, screenshot and validation checklist.
