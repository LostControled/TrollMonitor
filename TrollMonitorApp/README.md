# TrollMonitor (TrollStore HUD)

A TrollStore-installed global HUD prototype showing per-processor CPU load and estimated system RAM usage. It is not a jailbreak tweak.

## Architecture

This follows the non-jailbroken HUD approach used by [Lessica/TrollSpeed](https://github.com/Lessica/TrollSpeed): a TrollStore-installed app starts a separate HUD process with the root persona; that process uses the accessibility window-hosting mechanism and private system entitlements to display above other apps.

CPU load is sampled from Mach processor tick counters once per second. RAM is an estimate based on physical memory minus free, speculative and purgeable pages. Its accounting may differ from other system utilities.

This is an experimental prototype until installed and tested on-device.
