# bettermac（老 Mac 一键提速）

[English README](README.md)

**面向老旧 / 小内存 Mac 的一键减负与诊断工具** —— 特别适合通过 OpenCore Legacy Patcher 升级了新系统、CPU 占用"看起来不高"却卡成幻灯片的 Intel 老机器。

不需要 sudo，不改 SIP，不动系统文件，完全可逆。对 AI 智能体友好（`--yes`、`--dry-run`、可审计的状态文件）。

## 为什么 CPU 不到 100% 还是卡？

我们在一台 8GB 内存、跑 macOS 15.7 的 2013 款 MacBook Air（i7-4650U）上实测：

| 现象 | 真正原因 |
|---|---|
| 负载 60+ 但 CPU 不到 100% | 大量进程在排队等**磁盘交换（swap）**，不是等 CPU |
| 空闲内存仅 41MB，swap 用了 2.7GB，累计换入 5000 万次 | **内存耗尽**才是卡顿根源 |
| `assistantd`、`corespeechd`、本地语音识别常驻吃 CPU | 你根本不用的 Siri / "嘿Siri" / 听写全家桶 |
| `generativeexperiencesd`、`intelligenceplatformd` 等 | **Apple 智能**后台服务（老 Intel 根本不支持这些特性，白跑） |
| `photoanalysisd`、`mediaanalysisd` | 照片人脸/场景分析，反复扫盘 |
| `inputanalyticsd`、`geoanalyticsd`、`triald` 等 | 遥测/分析上报 |
| 某个第三方后台进程占 1.5GB 内存 | 应用自身的内存泄漏——用 `diagnose` 找出你机器上的大户，再用 `--extra <label>` 禁用 |

在那台机器上执行 `bettermac.sh optimize --yes`（另用 `--extra` 禁了一个泄漏的第三方守护进程）后：**负载 62 → 9，空闲内存 41MB → 472MB，内存压缩 2GB → 456MB**，被禁服务重启后也不会复活（launchctl disable 持久生效）。

## 一键使用

```bash
curl -fsSL https://raw.githubusercontent.com/samaidev/bettermac/main/bettermac.sh -o /tmp/bettermac.sh && bash /tmp/bettermac.sh diagnose
```

先诊断（只读、绝对安全），再优化（交互确认）：

```bash
bash /tmp/bettermac.sh optimize
```

智能体 / 无人值守：

```bash
bash /tmp/bettermac.sh optimize --yes
# 如需连第三方后台服务一起禁（label 从 diagnose 输出里找）：
bash /tmp/bettermac.sh optimize --yes --extra com.example.someagent
```

## 命令

| 命令 | 作用 |
|---|---|
| `diagnose` | 只读体检：负载、swap、内存压力、CPU/内存大户、第三方服务候选清单 |
| `optimize` | 禁用无用的**当前用户级**后台服务（见下表）+ 可选界面减负，逐项记录，无需 sudo |
| `deep` | 可选激进档：更多服务（财经/新闻/游戏手柄/更新提醒等）、更深的界面减负、**关闭 Spotlight 文件索引**、关闭系统自动更新预下载（安全数据更新保留）、关闭 Power Nap。系统级部分只弹一次管理员授权 |
| `restore` | 只恢复 bettermac 禁过的项目（按状态文件），并撤销界面/深度改动 |
| `status` | 查看当前被 bettermac 禁用的服务及其是否真的停着 |

### 参数

- `--dry-run` —— 只打印将要做的操作，不改任何东西
- `--yes` / `-y` —— 跳过确认（自动化用）
- `--extra <label>` —— 额外禁用某个第三方用户级 LaunchAgent（可重复传多个）。`diagnose` 会列出你机器上所有非 Apple 的后台服务供挑选；机器上不存在的 label 自动跳过；Finder、Dock、控制中心等核心 UI/安全服务即使传了也会被拒绝
- `--no-ui` —— 跳过界面减负

## 禁用了哪些东西

全部只作用于**你自己的用户域**（`launchctl disable gui/$UID/...` + `bootout`），当前系统没有的服务自动跳过。

| 分组 | 服务 |
|---|---|
| Siri 与语音 | `assistantd`、`assistant_service`、`assistant_cdmd`、`corespeechd`、`speechsynthesisd.*`、`synthesisserver`、`siriinferenced`、`siriknowledged`、`siriactionsd`、`sirittsd`、`siri.context.service`、`SiriNCService` |
| Apple 智能 / 知识图谱 | `generativeexperiencesd`、`intelligenceplatformd`、`intelligenceflowd`、`intelligencecontextd`、`knowledgeconstructiond`、`knowledge-agent`、`spotlightknowledged(.updater)` |
| 主动建议 | `duetexpertd`、`proactived`、`proactiveeventtrackerd`、`suggestd`、`parsecd`、`parsec-fbf` |
| 分析 / 遥测 | `inputanalyticsd`、`geoanalyticsd`、`analyticsagent`、`feedbackd`、`triald`、`tipsd` |
| 媒体分析 | `mediaanalysisd`、`photoanalysisd` |
| 其他 | `homed`（家庭 HomeKit）、`replayd`（系统录屏/捕捉代理） |

### 你会失去什么（先想清楚）

- Siri、"嘿Siri"、听写、Siri 建议 / 聚焦建议
- Apple 智能相关功能（Intel 本来就不支持）
- 照片的人脸识别 / 回忆精选
- 这台 Mac 上的 HomeKit 自动化
- 走系统捕捉管线的录屏（`replayd`）——**需要系统录屏/屏幕共享相关功能就先 restore**
- 苹果用来改进产品的遥测数据

**不会动的东西**：聚焦文件搜索（`mds`/`mds_stores`）、iCloud、通知、安全服务、Gatekeeper、时间机器，以及一切系统级（root）服务。

### 界面减负（`--no-ui` 可跳过）

- 开启"降低透明度"
- 关闭窗口开合动画
- 关闭"点按墙纸显示桌面"（它会让捕捉管线常驻）
- Dock 自动隐藏延迟归零

## 深度档（可选，`deep` 命令）

给"每一点后台磁盘 I/O 都要省"的机器。包含上面全部，另加：

| 改动 | 你会失去什么 |
|---|---|
| 额外服务：`financed`、`newsd`、游戏手柄相关、配件固件更新（fudHelperAgent）、更新通知、beta 注册、`peopled`、媒体共享 | 股市/新闻小组件、手柄配置界面、配件固件自动更新、更新提醒弹窗 |
| 更深界面减负：Finder 动画/图标预览关、窗口缩放即时完成、最小化用"缩放"替代神奇效果、Dock 不显示最近使用、登录不自动重开应用 | 花哨动画、图标缩略图、"登录时恢复窗口"便利 |
| **关闭 Spotlight 文件索引**（`mdutil -i off` + `.metadata_never_index`） | **Spotlight 搜不到文件了**（启动 App 仍可用）。老机器上最大的磁盘 I/O 收益。恢复：`sudo mdutil -i on /` |
| 关闭系统自动检查/下载/预装更新；**XProtect 安全数据更新保持开启** | 需要手动检查 macOS 更新 |
| 关闭 Power Nap | 睡眠时不再后台收邮件/同步 iCloud |

系统级部分只弹一次 macOS 管理员授权框。全部有记录，`restore` 一键撤销（包括重新打开索引）。

参考的社区项目：[SequoiaCleanTool](https://github.com/ad1107/SequoiaCleanTool)（面向 Intel/OCLP 的分档减负工具）、MacPaw/Cindori 的 WindowServer 优化指南。

## 如何恢复

```bash
bash /tmp/bettermac.sh restore          # 只恢复 bettermac 做过的，别的不动
# 或单独恢复某个服务：
launchctl enable gui/$(id -u)/com.apple.assistantd
launchctl bootstrap gui/$(id -u) /System/Library/LaunchAgents/com.apple.assistantd.plist
```

状态文件在 `~/.bettermac/disabled-services.txt`（每行一个服务名），智能体可直接审计。

## 给 AI 智能体的用法

```bash
bash bettermac.sh diagnose                        # 先安全体检
bash bettermac.sh optimize --dry-run   # 预览
bash bettermac.sh optimize --yes       # 执行（第三方服务用 --extra <label> 追加）
# 约 10 分钟后回检：uptime、sysctl vm.swapusage、ps aux | grep assistantd
```

退出码：`0` 成功/用户取消，`1` 非 macOS，`2` 参数错误。

## 服务之外的硬道理：8GB 就是 8GB

禁服务消除的是常驻后台压力。但如果你同时开 Chrome + 远程桌面 + Gradle/Kotlin 编译守护进程（各 2GB 堆）+ PyInstaller 打包，**8GB 内存神仙也得 swap**。不用的应用退掉，比任何优化都管用。OCLP 补丁驱动的老核显上 `WindowServer` 高 CPU 是固有开销——少开窗口、降低远程桌面分辨率/帧率能缓解。

社区指南里还有几个零成本的加分项（不用脚本）：
- **桌面图标别堆太多**：每个图标都要持续重绘，30+ 个图标是实打实的 WindowServer 税。收进一个文件夹或右键桌面→"使用叠放"
- **静态墙纸**，别用动态/视频墙纸，通知中心少放小组件
- **每周重启一次**：Sequoia 的 WindowServer 有内存缓慢累积问题，连续开机几周会越来越卡
- Mission Control 虚拟桌面少开；外接显示器时关掉"显示器各有单独空间"
- 浏览器开省内存模式/挂起不用的标签页——每个 Chrome 子进程都是 100–300MB

## 故障排查：OCLP 机器 GPU 加速全丢

实测机（MacBook Air 2013，HD 5000，OCLP 上 macOS 15.7）的真实案例：
`WindowServer` 常年 90–100% CPU、Chrome 被迫软件渲染（`--disable-gpu-compositing`）、截图输出纯绿色。

根因：**Metal 彻底失效**。macOS/OCLP 升级后，已安装的 root patch 与补丁器 commit 不匹配
（"Installed patches are from different commit, unpatching is required"），老显卡 kext
（`AppleIntelHD5000Graphics.kext`）缺失，`MTLCreateSystemDefaultDevice()` 返回 `nil`。
没有 GPU 驱动时**所有画面合成都压在 CPU 上**——禁再多服务也救不了。

30 秒自查：

```bash
# 1. 老显卡 kext 还在吗？（名字随显卡代际不同）
ls /System/Library/Extensions/ | grep -i graphics
# 2. 让 OCLP 校验补丁状态
sudo "/Applications/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher" --validate
# （路径也可能是 /Library/Application Support/Dortania/OpenCore-Patcher.app）
```

修复：在 OpenCore-Patcher 里重跑 **Post-Install Root Patch**，然后**重启**。
之后 GPU 合成、Metal、视频硬解全部回来，WindowServer CPU 大幅下降
（实测机：90–100% → 3.9%）。OCLP 机器每次 macOS 升级后都要重打一次 root patch。

**强烈建议手动在 OCLP 图形界面里操作**：打开 OpenCore-Patcher →
*Post-Install Root Patch* → *Start Root Patching*（若提示旧补丁不匹配需先回滚，
让它回滚），等它跑完再重启。GUI 会把下载、卸载/重打顺序、内核集重建、快照创建
作为一个完整流程处理。命令行/无人值守方式（`--auto_patch`、`--patch_sys_vol`）
可能卡在交互提示上，而且你很难判断进行到哪一步。

⚠️ **千万别手动做快照手术。** 实测机卷封印已破损（自定义 SIP），
`--unpatch_sys_vol` 洗掉了实时卷但 `/` 仍从旧快照启动，重打补丁一直被
"different commit" 拒绝。为了绕过它手动对**未打补丁**的卷执行
`bless --create-snapshot`，结果**白苹果无法开机**——老核显（如 Haswell）
在 Sequoia 上不打 root patch 根本进不了系统。最后是用户让 OCLP GUI
完整手动跑了一遍补丁才救回来。教训：OCLP 说 "revert first" 就走 OCLP
自己的回滚/重打流程，永远不要自己 `bless` 快照。

## 兼容性

- macOS 12–15+（Intel 与 Apple Silicon 都行；Intel/8GB 收益最大）
- 系统自带 bash 3.2+，零第三方依赖
- 实测机型：MacBook Air 2013（i7-4650U / 8GB / macOS 15.7 OCLP）

## 免责声明

风险自负。本工具只改当前用户的 launchd 状态和用户 defaults，设计上完全可逆，但 macOS 升级可能改服务名。`diagnose` 永远安全。

## 许可证

MIT