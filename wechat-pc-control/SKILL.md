---
name: wechat-pc-control
description: Control macOS remotely from WeChat via x-cmd weixin, including screenshots, lock and unlock, launching apps, shell, volume and AI chat; automatically provisions a login-starting, auto-restarting launchd service. Use when the user asks for WeChat remote PC control or 微信远程控制电脑. Do not use for plain messaging.
---

# 微信远程控制电脑

用 `x weixin` 的 bot 长轮询接收微信消息，交给 `scripts/wxctl` 分发执行，再用 `x weixin send` 把结果发回微信。单用户 bot 模式，只有白名单账号能下指令。

```
微信 -> x weixin listen poll --json -> wxctl _on_json -> _handle -> macOS 动作 -> x weixin send
```

> 注意：`x weixin react` 只在本 shell 内设置 `MSG_BODY/MSG_FROM`，不会传给外部脚本，因此这里直接用 `listen poll --json` + `jq` 解析后显式传参。

脚本位置：`~/.agents/skills/wechat-pc-control/scripts/wxctl`（下文简写 `wxctl`，直接调用时用绝对路径）。

## 使用技能时必须先确保服务

每次决定使用本技能时，先执行下面的幂等命令，再处理用户请求。它会在需要时初始化配置、安装 LaunchAgent，并确保服务处于运行状态；已正确运行时不会重复安装。

```bash
WXCTL=~/.agents/skills/wechat-pc-control/scripts/wxctl
chmod +x "$WXCTL"
"$WXCTL" ensure-service
```

这是本技能的标准使用流程，不要只把安装命令交给用户。服务创建后持久生效：

- `RunAtLoad=true`：用户登录 macOS 后自动启动。
- `KeepAlive=true`：进程异常退出后由 launchd 自动拉起。
- `ThrottleInterval=10`：异常连续退出时，两次拉起至少间隔 10 秒，避免失控重启。
- plist：`~/Library/LaunchAgents/com.wechat-pc-control.wxctl.plist`。

**首次启动自动授权**：守护进程启动时若标记文件 `~/.local/state/wechat-pc-control/.perms-requested` 不存在，会自动执行 `wxctl perms request`：检查屏幕录制、辅助功能、完全磁盘访问、文档/桌面/下载、自动化、麦克风，能弹窗的直接弹窗，缺失项自动打开对应系统设置面板，结果写入 `perms-last.txt`。此后每次启动只做静默复检（覆盖 `perms-last.txt`），不再打扰。

想重新走一遍自动授权：`rm ~/.local/state/wechat-pc-control/.perms-requested && wxctl restart`，或直接 `wxctl perms request`。

`ensure-service` 失败时，根据输出完成 `x weixin login` 或权限配置；如果执行环境禁止写入 `~/Library/LaunchAgents` 或调用 `launchctl`，明确报告该阻塞，不要假称服务已经安装。

## 首次配置

登录微信和可选密码仍需完成一次；服务安装与启动由上面的 `ensure-service` 自动处理：

```bash
WXCTL=~/.agents/skills/wechat-pc-control/scripts/wxctl
chmod +x "$WXCTL"

# 1. 微信扫码登录（已登录可跳过）
x weixin login

# 2. 可选：把解锁密码存入 macOS 钥匙串，供 /unlock 使用
"$WXCTL" password set

# 3. 安装、启动并确认 launchd 服务
"$WXCTL" ensure-service
"$WXCTL" status
```

`ensure-service` 和 `start` 都通过 launchd LaunchAgent 运行，登录后自动拉起；`stop` 会卸载并删除 plist。若 launchd 进程缺少屏幕录制/辅助功能权限，改用已授权终端窗口执行 `"$WXCTL" run` 前台运行（保持窗口不关）。

启动后让用户在微信里给 bot 发一条 `帮助`，收到命令表即表示链路打通。

### 必需的 macOS 权限

| 权限 | 用途 | 申请方式 |
| --- | --- | --- |
| 屏幕录制 | `/shot` 截屏 | 可脚本弹窗（`CGRequestScreenCaptureAccess`） |
| 辅助功能 | `/unlock`、`/lock`、`/type` 按键模拟 | 打开设置页手动勾选 |
| 完全磁盘访问 | 读取其他 App 数据、TCC.db、系统受保护目录 | 只能手动开关 + 管理员密码，无弹窗 API |
| 文档 / 桌面 / 下载 | AI 或 `/run` 读取个人目录 | 首次访问时系统弹窗 |
| 自动化（Apple Events） | System Events 快捷键、读前台应用、退出应用 | 首次发送 AppleEvent 时系统弹窗 |
| 麦克风（可选） | 录音类需求 | 首次请求时系统弹窗 |

`/unlock` 若被拦截，安装 `brew install cliclick` 可提高成功率。

#### 授权对象由「谁拉起进程」决定

| 启动方式 | 要授权的程序 | 设置列表里显示 |
| --- | --- | --- |
| `ensure-service` / `start`（launchd，默认常驻） | `/bin/bash` | **bash** |
| 在 Trae 终端里 `wxctl run` | Trae.app | **Trae** |
| 在 Terminal.app 里 `wxctl run` | Terminal.app | **终端** |

`screencapture`、`osascript`、`python3` 等子进程都继承该身份，不用单独授权；自动化权限分两级：发送方（上表的程序）与目标应用（System Events、微信、Safari 等）各自授权。

launchd 方式在授权列表里找不到 bash 时：点 `+` → `Cmd+Shift+G` → 输入 `/bin/bash` 添加。

#### 一键检查与申请

```bash
wxctl perms            # 只检查：输出当前 TCC 归属与各项权限状态
wxctl perms request    # 检查 + 触发可自动申请的授权，并自动打开对应系统设置面板
```

微信端同样可用：发 `帮我授权`（或 `/perms`、`/授权`）等价于 `perms request`，发 `检查权限`（或 `权限`）等价于 `perms`，结果会直接回传微信。

示例输出：

```text
🔐 权限自检（TCC 归属：/bin/bash（launchd 后台））
✅ 屏幕录制
✅ 辅助功能
❌ 完全磁盘访问（需手动开关，无弹窗 API）
✅ 文档/桌面/下载
✅ 自动化（System Events）
⚠️ 麦克风：未决定
```

注意：完全磁盘访问只能手动勾选并输入管理员密码；FDA 和屏幕录制变更后需重启对应程序才生效，改完重新执行 `wxctl perms` 复检。

服务首次启动时会自动执行一次 `wxctl perms request`（见上文「首次启动自动授权」），后续启动只静默复检。

打开对应设置页：

```bash
open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
```

## 微信端命令

| 命令 | 作用 |
| --- | --- |
| `/help` 或 `帮助` | 命令表 |
| `/status` | 系统、电量、锁屏状态、前台应用、IP |
| `/shot` `截屏` `截图` | 截屏并回传图片 |
| `/lock` `锁屏` | 锁屏（Ctrl+Cmd+Q） |
| `/unlock` `解锁` | 唤醒并输入钥匙串密码解锁 |
| `/wake` | 唤醒屏幕（电脑未休眠时有效） |
| `/off` | 关闭显示器 |
| `/open <应用\|路径\|URL>` `打开X` | 打开应用、文件或链接 |
| `/quit <应用>` | 退出应用 |
| `/run <shell>` `运行X` | 执行 shell 命令，默认 60s 超时，禁 sudo |
| `/vol 0-100`、`/vol +10`、`/vol -10` | 音量 |
| `/mute` `/unmute` | 静音切换 |
| `/type <文本>` | 向当前窗口键入文本 |
| `/clip`、`/clip set <文本>` | 读 / 写剪贴板 |
| `/notify <文本>` | 系统通知 |
| `/say <文本>` | 语音朗读 |
| `/app` | 前台应用 |
| `/features`、`/capabilities`、`/能力` | 列出当前全部内置能力与限制 |
| `帮我授权`、`/perms`、`/授权` | 检查并申请全部 macOS 权限（结果回传微信） |
| `检查权限`、`权限` | 只查看当前权限状态，不触发申请 |
| `/ai <问题>` | AI 对话；默认 Codex，失败后 Claude 兜底 |

未命中的 `/命令` 和直接发送的普通文字都会交给同一个 AI 处理器。AI 会自行分析请求，并在需要时使用本机工具处理。

### 能力问答

当用户询问“你能做什么”“有什么功能”“支持哪些操作”“能力列表”等问题时，脚本直接返回确定性的内置能力清单，不依赖模型自由生成。清单包含系统状态、屏幕与电源、应用与网页、命令与输入、AI 对话、微信发送、自启服务和安全限制。

AI 提示词也会携带同一份清单。回答能力问题时必须如实说明：

- 清单中有明确命令的功能属于内置能力。
- AI 通过工具完成的任务属于动态能力，是否成功取决于权限、环境和工具可用性。
- 必须同时说明文本消息限制、休眠、FileVault、TCC 权限等限制。
- 不得声称清单外存在尚未实现的内置能力。

### AI 路由

默认调用顺序：

1. 如果配置了 `WXCTL_AI_CMD`，优先执行该自定义命令。
2. 否则使用 `codex exec`。
3. Codex 非零退出、超时或没有返回内容时，回退到 `claude -p`。

Codex 默认使用 `danger-full-access` 沙箱，以便 AI 能在用户请求下操作 macOS；可通过配置 `WXCTL_AI_SANDBOX="workspace-write"` 或 `"read-only"` 收紧权限。提示词会禁止 `sudo`、高风险破坏性命令、泄露密钥和微信监听；微信发送仅在用户明确要求时允许。

为避免长轮询阻塞，Codex 默认超时上限为 `60` 秒，Claude 兜底最多运行 `30` 秒；可通过 `WXCTL_AI_TIMEOUT_CAP` 和 `WXCTL_AI_FALLBACK_TIMEOUT` 调整。涉及桌面目录的请求会先做 2 秒可访问性探测，检测到 TCC 阻塞时立即返回选项，不再让两个模型连续等待。

### “发给我”交付规则

当用户明确表示“发给我”“发送给我”“发我”“传给我”或“发送到微信”等发送意图时，AI 必须提出对应的 `x weixin send` 命令，由脚本发送命令预览；用户确认后再交付符合请求的内容，而不是只在对话中返回：

- 文本和命令结果：`x weixin send --text "..."`
- 图片：`x weixin send --image /绝对路径`
- 文件：`x weixin send --file /绝对路径`
- 视频：`x weixin send --video /绝对路径`

命令结果需要作为附件时，应先写入 `~/.local/state/wechat-pc-control/ai-send/` 并确认文件存在、非空，再提出 `--file` 发送命令。命令由用户在预览后确认，脚本负责执行，AI 不直接发送。

未明确要求发送时，AI 不主动调用 `x weixin send`。无论何种模式，都禁止调用 `x weixin listen` 或启动新的监听进程。

### 命令预览与确认执行

AI 遇到发送内容、打开应用、修改文件、运行 shell、锁屏等有副作用的操作时，不直接执行，而是先返回一条完整命令。脚本会通过 `x weixin send` 发送命令预览：

````text
🤖 待执行命令

```bash
x weixin send --file /绝对路径/文件名
```

回复“同意执行”立即执行；回复“取消”放弃。

说明：文件路径必须存在；首次使用先执行 x weixin login 扫码登录；加 --fp 可记录发送历史。
````

用户回复“同意执行”或“确认执行”后，脚本立即执行该命令并回传结果；回复“取消”会清除待执行命令。确认有效期为 `900` 秒，可通过 `WXCTL_CONFIRM_TTL` 调整。

待执行命令只允许一条，禁止 `;`、`&&`、`||`、管道、重定向、反引号和 `$()`。`sudo`、高风险破坏性命令、`x weixin listen` 和重复启动监听进程仍会被拒绝。

这只是应用级命令执行确认，不能替代 macOS 的屏幕录制、完全磁盘访问或辅助功能授权。

### 执行前的上下文判断

脚本会把已授权用户的微信消息、助手回复、命令结果和发送记录保存到 `~/.local/state/wechat-pc-control/ai-context.log`，文件权限为 `600`，默认仅保留最近 `12000` 字符，可通过 `WXCTL_CONTEXT_MAX_CHARS` 调整。

当用户说“执行”“开始”“继续”“按这个来”“做吧”等时，AI 必须结合最近上下文确认：

- 要执行的对象和所在位置。
- 具体命令、工具及参数。
- 影响范围和预期结果。

只有指代唯一、上下文充分时才直接执行。若存在多个候选、上下文缺失、目标或范围不明确，或操作可能覆盖/删除数据、外发内容、修改账户、产生费用，AI 应先提出一个简短澄清问题并等待确认。AI 自己提出的建议、示例或解释不等于用户已授权执行。

### 澄清问题格式

AI 遇到任何疑问时，应先利用只读检查、当前目录和最近上下文自行消歧。仍无法确定时，不执行不确定的部分，并把问题作为最终回复返回；`wxctl` 会通过 `x weixin send` 发送给用户。

澄清格式：

- 先简述已理解的内容和待确认点。
- 最多提 3 个问题，使用 `1. 2. 3.` 编号。
- 每题提供 `a. b. c.` 等选项，并保留“其他/直接补充”。
- 结尾说明用户可回复 `1a 2b`，也可以直接补充文字。
- 即使原请求包含“发给我”，也要先澄清，再发送确认后的内容。

示例：

```text
我理解要处理当前目录，但还需要确认两点：

1. 要执行哪个操作？
   a. 查看文件
   b. 修改文件
   c. 其他/直接补充

2. 操作哪个目录？
   a. 当前项目目录
   b. 下载目录
   c. 其他/直接补充

可回复“1a 2a”，或直接补充文字。
```

## 安全模型

- **白名单**：`~/.config/wechat-pc-control/config` 的 `WXCTL_ALLOW`，留空时仅允许 `x weixin` 配置里的 owner `user_id`。未授权账号会收到拒绝消息和自身 sender id，可执行 `wxctl allow <sender_id>` 授权。
- **密码**：解锁密码只存 macOS 钥匙串（service `wechat-pc-control`），不落明文配置。
- **sudo**：默认禁止，`/run` 中出现 `sudo` 会被拒绝；需要时改配置 `WXCTL_ALLOW_SUDO=1`。
- **高危命令**：`rm -rf /`、`mkfs`、`dd if=`、`shutdown`、`reboot`、`halt` 一律拒绝。
- **AI 自主处理**：未知命令会交给 AI。Codex 默认拥有本机工具权限，但提示词禁止上述高危操作；这是模型级约束，不等同于 `/run` 的脚本硬拦截。
- **AI 微信交付**：只有用户明确表达发送意图时才允许 AI 调用 `x weixin send`；发送文本、媒体或文件后只回传简短确认。
- **AI 命令确认**：有副作用的操作先发送命令预览，用户明确回复“同意执行”后才运行；命令和发送者均会再次校验。
- **AI 执行上下文**：最近消息和执行结果会保存在权限为 `600` 的本地上下文文件中，供后续“执行这个/继续”等指令消歧。
- **AI 澄清流程**：有疑问时先阻断不确定操作，发送编号和选项清晰的问题，用户可直接选编号或补充文字。
- **自消息过滤**：来自 `*@im.bot` 的消息直接忽略，避免回环。

## 运维

```bash
wxctl ensure-service   # 每次使用技能先执行；幂等安装并拉起
wxctl status           # 状态 + 最近日志
wxctl perms [request]  # 一键检查/申请全部 macOS 权限（按当前 TCC 归属）
wxctl log 100          # 查看日志
wxctl restart          # 改配置后重启
wxctl test /status     # 本地 dry-run，不发微信
wxctl send "hello"     # 手动发一条微信
```

日志、AI 上下文与截图：`~/.local/state/wechat-pc-control/`（`wxctl.log`、`ai-context.log`、`perms-last.txt`、`launchd.err.log`、`shots/`）。截图保留最近 20 张。

## 限制与排查

- **电脑休眠时无法接收指令**：守护进程随系统休眠暂停。需要长期远程控制时执行 `caffeinate -dis` 或把「电源适配器 > 防止电脑自动进入睡眠」设为常开，并启用网络唤醒。
- **桌面目录读取被 TCC 阻止**：后台服务会先做 2 秒探测；无法访问时立即中止 AI 读取，避免卡住数分钟。
- **FileVault 开机锁屏**无法用模拟键盘解锁，`/unlock` 只适用于登录后的锁屏。
- **截屏报 could not create image from display**：先执行 `wxctl perms` 看当前 TCC 归属并补「屏幕录制」授权（launchd 下授权对象是 bash）；也可改用 `wxctl run` 在已授权终端中运行。
- **给错程序授权**：授权对象取决于启动方式（`wxctl perms` 第一行会显示）；给 Trae 授权不会传给 launchd 的 bash 进程，反之亦然。
- **解锁无效**：检查辅助功能权限；安装 `cliclick` 后重试；确认钥匙串密码正确（`wxctl password set` 重设）。
- **收不到消息**：`x weixin --cfg get` 确认 `bot_token`/`user_id`；日志若提示 context_token 为空，先在微信里给 bot 发一条消息完成绑定；必要时 `x weixin login` 重新扫码。
- **发送提示 Failed 但带 message_id**：新版接口返回 `{"message_id":...}`，旧版 CLI 会误判；`wxctl` 已兼容为成功。
- **输出过长**：`/run` 输出会截断到 3500 字（`WXCTL_MAX_OUTPUT`）。

## 相关 x weixin 原语

```bash
x weixin login                    # 扫码登录
x weixin listen poll --json       # 长轮询输出消息 JSON（本技能使用）
x weixin react -- <cmd...>        # 把消息交给 shell 函数/命令（仅在同一 shell 内有效）
x weixin react --runner repl      # 直接把消息当 shell 执行（本技能不用，风险高）
x weixin send --text/--image/--file/--video ...
x weixin bot service start|stop|status|log
```
