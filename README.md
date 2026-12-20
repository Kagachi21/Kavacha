<div align="center">

<img src="./assets/Kavacha.png" alt="Kavacha" width="512" height="512"/>
</div>

---
<div align="center">

[![Module Version](https://img.shields.io/badge/Module_Version-v9.0-44cc11?style=for-the-badge)](https://github.com/Kagachi21/Kavacha/releases/tag/v9.0)
[![Download](https://img.shields.io/github/downloads/Kagachi21/Kavacha/total?style=for-the-badge&cacheSeconds=2&color=44cc11)](https://github.com/Kagachi21/Kavacha/releases)
[![GitHub Repository](https://img.shields.io/badge/GitHub-Kagachi21%2FKavacha-252850?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Kagachi21/Kavacha)
[![Issue Tracker](https://img.shields.io/badge/Report_Issue-252850?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Kagachi21/Kavacha/issues)
[![Original Re-Malwack](https://img.shields.io/badge/Original-Re--Malwack-252850?style=for-the-badge&logo=github&logoColor=white)](https://github.com/ZG089/Re-Malwack)
![Built with](https://img.shields.io/badge/Made_with-Love_❤-44cc11?style=for-the-badge)
</div>

**Kavacha** (Sanskrit for "armour") is a systemless hosts-based ad-blocker, malware and tracker blocker for Android root managers. It is a full rework of [Re-Malwack](https://github.com/ZG089/Re-Malwack) by [ZG089](https://github.com/ZG089) with a complete rebrand, bug fixes, a reworked CLI and automatic migration of existing Re-Malwack data.

> [!IMPORTANT]
> **Upgrading from Re-Malwack?** Your existing data at `/data/adb/Re-Malwack` (config, profiles, whitelist, blacklist, custom rules, sources, blocklist cache) is migrated automatically to `/data/adb/Kavacha` during installation or on first run. Legacy `rmlwk` command aliases are kept for compatibility.

## Table of Contents
- [Features // What makes this module special?](#features--what-makes-this-module-special)
- [Requirements](#requirements)
- [How to use Kavacha](#how-to-use-kavacha)
  - [Option 1 - Via WebUI](#option-1---via-webui)
  - [Option 2 - Terminal](#option-2---terminal)
  - [Option 3 - Local VPN (no root)](#option-3---local-vpn-no-root)
- [Download](#download)
- [FAQ](#faq)
- [Credits List](#credits-list)
- [License](#license)

## Features // What makes this module special?

- ⛔ Blocks ads, malware and trackers by default[*], and can additionally block porn, gambling, fake news, social media and Google Safe Browsing categories
- ⚙ Manage the hosts file (whitelist & blacklist, custom rules, sources, profiles, reset, auto-update) with changes applied ***instantly*** without a reboot
- 💡 Smart protection status indicator in the module description
- 📦 Ships with curated ad-block profiles (`lite`, `balanced`, `default`, `aggressive`), auto-selected at install based on device memory
- 💫 Supports **wildcard whitelisting** (`*.example.com`, `*suffix`, `prefix*`) — patterns are persisted and applied on every hosts update
- 🧰 App-like Material Design WebUI built with Vite _(thanks to [@KOWX712](https://github.com/KOWX712))_
- ⏸ Pause/resume protection without disabling the module
- ⛑ Handles hosts mounts by itself and detects mount failures
- ▶ Customisable module action button (Update hosts / Pause & Resume protection)
- 🔄 Shows blocked entry counts per source and per blocklist
- 🔎 Domain query tool: check if a domain is blocked, redirected, or not blocked, with the source of the block
- 📝 Custom hosts rules (`IP domain`) and custom sources
- 💉 Supports [zn-hostsredirect](https://github.com/aviraxp/ZN-hostsredirect/)
- 🧲 Imports your setup from AdAway and bindhosts during installation
- 🕒 Auto-update via `crond` (busybox/toybox) with a background fallback loop, configurable interval (1–24 hours)
- 📝 Detailed per-action logging with log export (`kavacha --export-logs`)
- 🛠 Supports Magisk, APatch, KernelSU and their variants
- 🔧 Reworked, more robust shell code and a cleaner WebUI

> [!CAUTION]
> **Kavacha comes with a pre-configured ad-block system you can use without setting anything up. However, some ads such as in-app sponsored posts on Facebook or Spotify ads shown to "non-premium" users are _NOT_ blocked because they are rendered inside the app itself. Stay aware.**

> [!TIP]
> **A profile is a group of hosts sources in one file. Built-in profiles differ in blocking level and one is automatically selected during installation based on your device resources. You can switch profiles at any time and customise each one (added/removed sources, enabled/disabled sources) per your liking.**

> [!CAUTION]
> **Only hosts-format files (Linux/Windows hosts) are accepted as sources.**

## Requirements

> [!IMPORTANT]
> - **Stable internet connection** (you can also install the module offline and update hosts later after reboot)
> - A supported root manager: Magisk, KernelSU, APatch (or variants)

> [!CAUTION]
> - **Do not use this module together with other ad-blocking modules/apps, such as AdAway or Magisk's built-in systemless hosts module.** Kavacha automatically disables conflicting hosts modules on boot and during installation.
> - If ads are not blocked in Chromium-based browsers, disable "Umount modules" for the target browser in KernelSU (or disable LiteMode in APatch) and try again.

## How to use Kavacha

### Option 1 - Via WebUI

- Kavacha WebUI can be accessed using [KernelSU](https://github.com/tiann/KernelSU), [KSUWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone) / [KOW's fork](https://github.com/KOWX712/KsuWebUIStandalone), [APatch](https://github.com/bmax121/APatch) and [MMRL](https://github.com/DerGoogler/MMRL).

### Option 2 - Terminal

- Run `su`, then run `kavacha` (or the legacy alias `rmlwk`) to show the help message:

```sh
[i] Usage: kavacha [--argument] OPTIONAL: [--quiet]
============= Hosts Management =============
--adblock-switch, -as: Toggle protections on/off.
--profile, -p <default|lite|balanced|aggressive|custom>: Switch adblock level profile.
--reset-profile, -rp <profile>: Reset customizations of a profile.
--update-hosts, -u: Update the hosts file.
--reset, -r: Reset hosts file to default.
--auto-update, -a <enable|disable|interval> [hours]: Manage auto hosts update (1-24h, e.g. 6h/12/24/daily).
--action-mode, -am <update|pause>: Set what the module action button does.

============= Customization =============
--query-domain, -q <domain> [domain2 ...]: Query if a domain is blocked, redirected, or not blocked.
--dns-logging, -dl <enable|disable>: Enable or disable DNS logging.
--custom-rule, -cr <add|remove> <IP> <domain>: Add or remove custom hosts rules.

============= Sources Management =============
--whitelist, -w <add|remove> <domain|pattern> <domain2> ...: Whitelist domain(s).
--blacklist, -b <add|remove> <domain1> <domain2> ...: Blacklist domain(s).
--custom-source, -c <add|remove|enable|disable|edit> ...: Manage custom hosts sources.

============= Block Lists Categories =============
--block-porn, -bp <enable|disable>: Enable or disable porn domains blocking.
--block-gambling, -bg <enable|disable>: Enable or disable gambling domains blocking.
--block-fakenews, -bf <enable|disable>: Enable or disable fake news domains blocking.
--block-social, -bs <enable|disable>: Enable or disable social media domains blocking.
--block-trackers, -bt <enable|disable>: Enable or disable tracker domains blocking.
--block-safebrowsing, -bsb <enable|disable>: Enable or disable Google Safe Browsing domains blocking.

============= Information =============
--status, -st: Show protection status summary.
--export-logs, -e: Export logs to a tarball in Download directory.
--version, -v: Display module version.
--help, -h: Display help.

Example command: su -c kavacha --update-hosts
```

Useful examples:

```sh
su -c kavacha --update-hosts                     # refresh hosts from enabled sources
su -c kavacha -p balanced                        # switch profile
su -c kavacha -w add '*.example.com'             # wildcard whitelist (persists across updates)
su -c kavacha -b add ads.example.com             # blacklist (pinned across updates/resets)
su -c kavacha -cr add 0.0.0.0 tracker.example    # custom hosts rule
su -c kavacha -q ads.example.com                 # query a domain
su -c kavacha -st                                # status summary
su -c kavacha -a enable 6h                       # auto-update every 6 hours
su -c kavacha -a interval 12                     # change auto-update interval
su -c kavacha -am pause                          # action button = pause/resume
```

### Option 3 - Local VPN (no root)

- You can still protect your device without root by using ready-to-use hosts sources (for example from the [Re-Malwack hosts repo](https://github.com/Re-Malwack/hosts)) with apps such as [DNSnet](https://play.google.com/store/apps/details?id=dev.clombardo.dnsnet) or [AdAway](https://f-droid.org/packages/org.adaway/).

## Download

- From the [GitHub Releases](https://github.com/Kagachi21/Kavacha/releases/latest) section.

## FAQ

> [!TIP]
> **How does this module block ads?**
> - It systemlessly bind-mounts a curated `hosts` file over `/system/etc/hosts`, denying connections to ad, malware and tracker domains at the DNS level.

> [!TIP]
> **How do I import my setup from Bindhosts / AdAway?**
> - **Bindhosts:** keep the module enabled, flash Kavacha and choose to import when prompted during installation.
> - **AdAway:** export an AdAway backup, place it in `Downloads/adaway-backup.json` on internal storage; Kavacha detects it during installation and offers to import it.

> [!TIP]
> **I found a problem**
> - Export logs from the WebUI (or `su -c kavacha --export-logs`) and open an [issue](https://github.com/Kagachi21/Kavacha/issues) with the log attached.

> [!TIP]
> **Ad-blocking doesn't work in some apps (e.g. Chrome)**
> - Make sure "Umount modules" is disabled for the target app in KernelSU, or LiteMode is disabled in APatch. If the issue persists, try a stronger profile or add a more robust hosts source.

> [!TIP]
> **How do I migrate from Re-Malwack?**
> - Just flash Kavacha. The legacy data directory `/data/adb/Re-Malwack` is moved to `/data/adb/Kavacha` automatically (and a copy is kept if moving is not possible). The old `rmlwk` command remains as an alias for `kavacha`.

> [!TIP]
> **Can I contribute?**
> - Yes! Open an issue or a pull request at [Kagachi21/Kavacha](https://github.com/Kagachi21/Kavacha).

## Credits List

### 1 - Kavacha
- [@Kagachi21](https://github.com/Kagachi21) - Rework, rebrand & maintenance

### 2 - Original Re-Malwack
- [@ZG089](https://github.com/ZG089) - Re-Malwack founder & main developer
- [@KOWX712](https://github.com/KOWX712) - WebUI & contributor
- [@ikuyo-kita07](https://github.com/ikuyo-kita07/) - Contributor
- [@GalaxyA14user](https://github.com/GalaxyA14user) - Bug fixes & contributor
- [@myzanori](https://github.com/myzanori) - Testing & feedback
- [@dnascorpionofficial](https://github.com/dnascorpionofficial) - Testing & feedback

### 3 - Hosts Sources Providers
- [@Hagezi](https://github.com/hagezi)
- [@badmojr](https://github.com/badmojr)
- [@StevenBlack](https://github.com/StevenBlack)
- [@r-a-y](https://github.com/r-a-y)
- [@Rem01Gaming](https://github.com/Rem01Gaming)
- [@blocklistproject](https://github.com/blocklistproject)

### 4 - Foundational Supporters
- [@person0z](https://github.com/Person0z) - Malwack founder
- [@topjohnwu](https://github.com/topjohnwu) - Magisk founder

### 5 - Acknowledgment
- [jqlang/jq](https://github.com/jqlang/jq) - Command-line JSON processor
- [iqiyi/xHook](https://github.com/iqiyi/xHook) - PLT hook library for Android native ELF

## License

Licensed under the [GPL-3.0 License](./LICENSE). Original work Copyright (c) ZG089; Kavacha rework by Kagachi21.
