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

在「系统设置 > 隐私与安全性」中，为运行本服务的应用（Trae / 终端）授权：

- **屏幕录制** — `/shot` 截屏
- **辅助功能** — `/unlock`、`/type`、`/lock` 的按键模拟
- 首次调用可能弹窗，允许即可；`/unlock` 若被拦截，安装 `brew install cliclick` 可提高成功率

打开对应设置页：

```bash
open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
```

launchd 后台进程的 TCC 归属是 `bash`/`screencapture`，若授权列表里找不到它，用 `wxctl run` 在 Terminal.app 中运行（Terminal 已授权即可）。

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
| `/ai <问题>` | AI 对话；直接发普通文字也走 AI |

## 安全模型

- **白名单**：`~/.config/wechat-pc-control/config` 的 `WXCTL_ALLOW`，留空时仅允许 `x weixin` 配置里的 owner `user_id`。未授权账号会收到拒绝消息和自身 sender id，可执行 `wxctl allow <sender_id>` 授权。
- **密码**：解锁密码只存 macOS 钥匙串（service `wechat-pc-control`），不落明文配置。
- **sudo**：默认禁止，`/run` 中出现 `sudo` 会被拒绝；需要时改配置 `WXCTL_ALLOW_SUDO=1`。
- **高危命令**：`rm -rf /`、`mkfs`、`dd if=`、`shutdown`、`reboot`、`halt` 一律拒绝。
- **自消息过滤**：来自 `*@im.bot` 的消息直接忽略，避免回环。

## 运维

```bash
wxctl ensure-service   # 每次使用技能先执行；幂等安装并拉起
wxctl status           # 状态 + 最近日志
wxctl log 100          # 查看日志
wxctl restart          # 改配置后重启
wxctl test /status     # 本地 dry-run，不发微信
wxctl send "hello"     # 手动发一条微信
```

日志与截图：`~/.local/state/wechat-pc-control/`（`wxctl.log`、`launchd.err.log`、`shots/`）。截图保留最近 20 张。

## 限制与排查

- **电脑休眠时无法接收指令**：守护进程随系统休眠暂停。需要长期远程控制时执行 `caffeinate -dis` 或把「电源适配器 > 防止电脑自动进入睡眠」设为常开，并启用网络唤醒。
- **FileVault 开机锁屏**无法用模拟键盘解锁，`/unlock` 只适用于登录后的锁屏。
- **截屏报 could not create image from display**：给终端或 Trae 补「屏幕录制」权限（见上方设置页 deeplink），或改用 `wxctl run` 在 Terminal 中运行。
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
