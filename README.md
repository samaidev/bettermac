# bettermac

[中文文档 README_cn](README_cn.md)

**One-shot debloat & diagnostics for old / low-RAM Macs** — especially Intel Macs running newer macOS (e.g. via OpenCore Legacy Patcher) that feel laggy even when CPU is "not at 100%".

No sudo. No SIP changes. No system files touched. Fully reversible. Agent-friendly (`--yes`, `--dry-run`, machine-readable state file).

## Why your Mac is laggy at "low" CPU

On an 8 GB Intel Mac running macOS 15, we measured:

| Symptom | Root cause |
|---|---|
| Load average 60+ with CPU < 100% | Dozens of processes queued on **swap/disk I/O**, not CPU |
| 41 MB free RAM, 2.7 GB swap used, 50M+ swapins | **RAM exhaustion** — the real bottleneck |
| `assistantd`, `corespeechd`, speech recognition busy | Siri / "Hey Siri" / dictation stack you never use |
| `generativeexperiencesd`, `intelligenceplatformd`, `knowledgeconstructiond`… | **Apple Intelligence** background daemons (useless on old Intel hardware) |
| `photoanalysisd`, `mediaanalysisd` | Photos face/scene analysis churning CPU + disk |
| `inputanalyticsd`, `geoanalyticsd`, `triald`, `feedbackd`… | Telemetry / analytics |
| A third-party daemon at 1.5 GB RSS | App-specific memory leak — find yours with `diagnose`, disable with `--extra <label>` |

After running `bettermac.sh optimize --yes` on that machine (plus `--extra` for one leaking third-party daemon): **load 62 → 9, free RAM 41 MB → 472 MB, memory compressor 2 GB → 456 MB**, and none of the disabled services came back (launchctl disable survives reboots).

## Quick start (one-liner)

```bash
curl -fsSL https://raw.githubusercontent.com/samaidev/bettermac/main/bettermac.sh -o /tmp/bettermac.sh && bash /tmp/bettermac.sh diagnose
```

Then optimize (interactive confirmation):

```bash
bash /tmp/bettermac.sh optimize
```

For agents / unattended use:

```bash
bash /tmp/bettermac.sh optimize --yes
# optionally add third-party agents you don't need (labels from `diagnose`):
bash /tmp/bettermac.sh optimize --yes --extra com.example.someagent
```

## Commands

| Command | What it does |
|---|---|
| `diagnose` | Read-only report: load, swap, RAM pressure, top CPU/RAM processes, third-party agent candidates. Safe on any Mac. |
| `optimize` | Disable useless **per-user** LaunchAgents (list below) + optional UI tweaks. Records every change. No sudo. |
| `deep` | Opt-in aggressive extras: more agents (finance/news/game controller/updater nags), deeper UI cuts, **Spotlight indexing OFF**, macOS auto-update staging OFF (security data updates stay on), Power Nap OFF. System parts use ONE admin prompt. |
| `restore` | Re-enable **only what bettermac disabled** (from its state files) and undo UI/deep tweaks. |
| `status` | Show what is currently disabled by bettermac and whether services stayed stopped. |

### Flags

- `--dry-run` — print actions, change nothing
- `--yes` / `-y` — no confirmation prompt (automation)
- `--extra <label>` — also disable a third-party per-user LaunchAgent (repeatable). `diagnose` lists the non-Apple agents on your machine so you can pick. Labels not present are skipped; core UI/security services (Finder, Dock, Control Center, …) are refused even if requested.
- `--no-ui` — skip UI tweaks

## What gets disabled

All in **your user domain only** (`launchctl disable gui/$UID/...` + `bootout`). Services missing on your macOS version are skipped automatically.

| Group | Services |
|---|---|
| Siri & speech | `assistantd`, `assistant_service`, `assistant_cdmd`, `corespeechd`, `speechsynthesisd.*`, `synthesisserver`, `siriinferenced`, `siriknowledged`, `siriactionsd`, `sirittsd`, `siri.context.service`, `SiriNCService` |
| Apple Intelligence / knowledge | `generativeexperiencesd`, `intelligenceplatformd`, `intelligenceflowd`, `intelligencecontextd`, `knowledgeconstructiond`, `knowledge-agent`, `spotlightknowledged(.updater)` |
| Proactive suggestions | `duetexpertd`, `proactived`, `proactiveeventtrackerd`, `suggestd`, `parsecd`, `parsec-fbf` |
| Analytics / telemetry | `inputanalyticsd`, `geoanalyticsd`, `analyticsagent`, `feedbackd`, `triald`, `tipsd` |
| Media analysis | `mediaanalysisd`, `photoanalysisd` |
| Misc | `homed` (HomeKit), `replayd` (screen recording/capture agent) |

### What you lose (be honest with yourself)

- Siri, "Hey Siri", dictation, Siri Suggestions / Spotlight suggestions
- Apple Intelligence features (not supported on Intel anyway)
- Photos face recognition / memories curation
- HomeKit automation from this Mac
- Screen-recording via the system capture pipeline (`replayd`) — third-party recorders that use their own capture may still work; **restore if you need system screen recording/sharing features**
- Telemetry Apple uses to improve products

**Not touched:** Spotlight file search (`mds`/`mds_stores`), iCloud, notifications, security services, Gatekeeper, Time Machine, anything system-wide.

### UI tweaks (skip with `--no-ui`)

- Reduce transparency ON (`com.apple.universalaccess reduceTransparency`)
- Window open/close animations OFF
- "Click wallpaper to show desktop" OFF (it keeps a capture pipeline warm)
- Dock autohide delay 0

## Deep profile (opt-in, `deep` command)

For machines where every bit of background I/O matters. Includes everything above plus:

| Change | What you lose |
|---|---|
| Extra agents off: `financed`, `newsd`, game-controller agents, accessory updater (`fudHelperAgent`), update notification manager, beta enrollment, `peopled`, media sharing | Stocks/News widgets, game controller config UI, accessory firmware auto-updates, update nags |
| Deeper UI cuts: Finder animations/icon previews off, instant window resize, scale (not genie) minimize, no recent apps in Dock, no app-relaunch on login | Fancy animations, icon thumbnails, "reopen windows on login" convenience |
| **Spotlight file indexing OFF** (`mdutil -i off` + `.metadata_never_index`) | **Spotlight stops finding files** (app launch still works). Biggest disk-I/O win on old Macs. Re-enable: `sudo mdutil -i on /` |
| macOS auto-check/download/install staging OFF; **XProtect/security data updates stay ON** | You must check for macOS updates manually |
| Power Nap OFF | No background mail/iCloud fetch while asleep |

System-level parts run through a single macOS admin authorization prompt. Everything is recorded and `restore` undoes it (including re-enabling indexing).

Community references that informed this profile: [SequoiaCleanTool](https://github.com/ad1107/SequoiaCleanTool) (profile-based Intel/OCLP debloat), MacPaw/Cindori WindowServer guides (transparency, desktop clutter, displays).

## Reversing

```bash
bash /tmp/bettermac.sh restore          # everything bettermac did, nothing else
# or a single service:
launchctl enable gui/$(id -u)/com.apple.assistantd
launchctl bootstrap gui/$(id -u) /System/Library/LaunchAgents/com.apple.assistantd.plist
```

State lives in `~/.bettermac/disabled-services.txt` (one label per line) — easy for agents to audit.

## For AI agents

```bash
# safe probe first
bash bettermac.sh diagnose
# preview
bash bettermac.sh optimize --dry-run
# apply (add --extra <label> for third-party agents found in diagnose)
bash bettermac.sh optimize --yes
# verify ~10 min later: uptime, sysctl vm.swapusage, ps aux | grep assistantd
```

Exit codes: `0` success/aborted-by-user, `1` not macOS, `2` bad arguments.

## Beyond services: the hard truth about 8 GB

Disabling daemons removes constant background pressure, but if you simultaneously run Chrome + a remote-desktop client + Gradle/Kotlin compile daemons (2 GB heaps each) + PyInstaller builds, **8 GB of RAM will swap no matter what**. Close what you don't use; that beats any tweak. On OCLP-patched old GPUs, high `WindowServer` CPU is inherent — fewer windows, lower remote-desktop resolution/framerate helps.

More low-effort wins (from community guides, no scripts needed):
- **Desktop clutter**: every desktop icon is redrawn constantly; move files into one folder or enable Stacks (right-click desktop → Use Stacks). 30+ icons is a real WindowServer tax.
- **Static wallpaper**, no dynamic/video wallpapers or widget-heavy Notification Center.
- **Reboot weekly**: WindowServer has a known memory-accumulation issue on Sequoia; uptime of weeks makes it worse.
- Fewer Mission Control Spaces; if using external displays, disable "Displays have separate Spaces".
- Browser: enable memory saver / suspend unused tabs; each Chrome helper is 100–300 MB.

## Troubleshooting: OCLP machines with dead GPU acceleration

Real-world case from our test machine (MacBook Air 2013, HD 5000, macOS 15.7 via OCLP):
`WindowServer` pinned at 90–100% CPU, Chrome forced into software rendering
(`--disable-gpu-compositing`), screenshots coming out solid green.

Root cause: **Metal was completely gone.** After a macOS/OCLP update the installed
root patches no longer matched the patcher commit ("Installed patches are from
different commit, unpatching is required"), the legacy GPU kext
(`AppleIntelHD5000Graphics.kext`) was missing, and `MTLCreateSystemDefaultDevice()`
returned `nil`. With no GPU driver, *everything* composits on the CPU — no amount of
service-disabling fixes that.

How to check (30 seconds):

```bash
# 1. Does the legacy GPU kext exist? (name varies by GPU generation)
ls /System/Library/Extensions/ | grep -i graphics
# 2. Ask OCLP to validate its patches
sudo "/Applications/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher" --validate
# (path may be /Library/Application Support/Dortania/OpenCore-Patcher.app)
```

Fix: re-run **Post-Install Root Patch** in OpenCore-Patcher, then **reboot**.
After that, GPU compositing, Metal and hardware video decode come back, and
WindowServer CPU drops dramatically (measured on our test machine: 90–100% → 3.9%).
Re-apply root patches after every macOS update on OCLP machines.

**Do it manually in the OCLP GUI — we strongly recommend it:**
open OpenCore-Patcher → *Post-Install Root Patch* → *Start Root Patching* (it will
ask to revert mismatched old patches first — let it), watch it finish, then reboot.
The GUI handles download, unpatch/repatch ordering, kernel collection rebuild and
snapshot creation as one atomic flow. Headless/CLI automation (`--auto_patch`,
`--patch_sys_vol`) can stall on interactive prompts and leaves you guessing which
stage you're in.

⚠️ **Never hand-roll snapshot surgery.** On our test machine the volume seal was
broken (custom SIP), so `--unpatch_sys_vol` cleaned the live volume but `/` still
booted the old snapshot, and repatching kept refusing with "different commit".
Manually running `bless --create-snapshot` on the *unpatched* volume to "fix" that
produced an **unbootable white-screen Apple logo** — legacy GPUs (e.g. Haswell)
cannot boot Sequoia without their root patches. The user recovered by letting the
OCLP GUI do a full manual patch run, which fixed everything. Lesson: if OCLP says
"revert first", use OCLP's own revert/repatch flow — never `bless` snapshots yourself.

## Compatibility

- macOS 12–15+ (Intel & Apple Silicon; biggest wins on Intel/8 GB)
- bash 3.2+ (stock macOS), no dependencies beyond stock tools
- Tested on: MacBook Air 2013 (i7-4650U, 8 GB, macOS 15.7 / OCLP)

## Disclaimer

Use at your own risk. This tool changes only per-user launchd state and user defaults; it is designed to be reversible, but macOS updates may rename services. `diagnose` is always safe.

## License

MIT