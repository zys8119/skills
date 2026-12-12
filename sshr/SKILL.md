---
name: sshr
description: 通过 SSH 隧道动态映射端口（本地转发 / 远程转发 / 双向），带目标端口检测、断线自动重连、端口自动避让和补全。使用前先以幂等方式确保全局已安装 sshr 命令：已安装则跳过，未安装则自动安装。当用户需要把远端服务映射到本地、把本地服务暴露到远端、维持稳定的 SSH 端口转发、执行远端命令并保持隧道时使用。
---

# sshr

`sshr` 是一个全局命令（bash 脚本），把 SSH 端口转发封装成可配置、可自愈的监控循环：先检测目标服务端口，再建立隧道，断开后按间隔无限重连。

技能目录下 `scripts/sshr` 存放脚本本体（下称 `$SKILL_DIR`，通常是 `~/.agents/skills/sshr` 或当前技能所在目录）。

## 使用技能时必须先确保全局安装（幂等）

每次决定使用本技能时，先执行下面这条幂等命令，再处理用户请求：

```bash
bash "$SKILL_DIR/scripts/install.sh"
```

行为：

- `command -v sshr` 已存在 → 输出已安装路径并跳过，不重复安装。
- 未安装 → 复制 `scripts/sshr` 到 `~/.local/bin/sshr` 并 `chmod +x`（无需 sudo）。
- `bash "$SKILL_DIR/scripts/install.sh" --force` → 用技能内脚本覆盖已安装版本；若原路径不可写（如 root 安装的 `/usr/local/bin/sshr`），会给出对应的 `sudo cp` 命令，不要假称已更新。

安装失败或 `sshr` 不在 PATH 时，明确报告阻塞，不要继续执行转发。

## 按需求执行

确认用户要映射的方向、目标主机、端口后，直接调用 `sshr`。常用示例：

```bash
# 把远端 127.0.0.1:7860 映射到本地 8888（L）
sshr -H yonglai -m L -l 8888 --local-target-port 7860

# 把本地 127.0.0.1:3000 暴露到远端 9000（R）
sshr -H yonglai -m R -r 9000 --remote-target-port 3000

# 双向（BOTH）
sshr -H yonglai -m BOTH -l 8888 -r 7860

# 只建隧道并执行远端命令（NONE + -c）
sshr -H yonglai -m NONE -c 'nvidia-smi'

# 密码认证：密码只从环境变量读取，需要已安装 sshpass
PASSWORD='***' sshr -H yonglai -m L -l 8888
```

关键参数：

| 参数 | 说明 | 默认 |
| --- | --- | --- |
| `-H, --host` | SSH 主机或 `~/.ssh/config` 别名 | `yonglai` |
| `-P, --port` | SSH 端口 | ssh 默认 22 |
| `-i, --key` | SSH 私钥路径 | ssh 默认密钥 |
| `-m, --mode` | `L` / `R` / `BOTH` / `NONE` | `L` |
| `-l, --local-port` | 本地监听端口 | `8888` |
| `--local-target-port` | L 模式远端目标端口 | `7860` |
| `-r, --remote-port` | R 模式远端监听端口 | `7860` |
| `--remote-target-port` | R 模式本地目标端口 | `8888` |
| `--auto-local-port` / `--auto-remote-port` | 端口被占用时自动避让（+1 递增再随机） | `false` |
| `--auto-port-range` / `--auto-local-port-range` | 递增尝试次数 | `100` |
| `--check-remote` | 连接前检测目标服务端口 | `true` |
| `--check-port` | 覆盖检测端口 | 按转发目标端口 |
| `--retry` | 断线重试间隔（秒） | `3` |
| `-c, --cmd` / `-s, --script` | 连接成功后远端执行的命令 / 本地脚本 | `echo hello word` |

`sshr --help` 可查看完整帮助。

## 后台运行与验证

`sshr` 是前台监控循环（每轮 `clear` 屏幕、断线自动重连），会一直阻塞，不要直接在需要返回结果的前台运行。用 nohup 放后台并记录 PID：

```bash
nohup sshr -H yonglai -m L -l 8888 > /tmp/sshr-8888.log 2>&1 &
echo $! > /tmp/sshr-8888.pid
sleep 3
tail -n 20 /tmp/sshr-8888.log
nc -z 127.0.0.1 8888 && echo "隧道已就绪"
```

- 日志中应出现目标端口检测、映射关系和“正在建立 SSH 连接”；`nc -z` 通过即本地端口已在监听。
- 目标服务未启动时，`--check-remote true` 会持续重试；需要先建隧道再启动服务时加 `--check-remote false`。
- 停止：

```bash
kill "$(cat /tmp/sshr-8888.pid)"
lsof -nP -iTCP:8888 -sTCP:LISTEN   # 仍被占用时 kill 残留的 ssh 进程
```

## 更新脚本（mds）

`mds`（mdsearch）是 fzf 交互式 Markdown 搜索工具，技能脚本的最新版本来自其中配置的文档「动态ssh映射本地端口」章节。

非交互更新（推荐由 Agent 执行）：

```bash
bash "$SKILL_DIR/scripts/update.sh"
```

它会读取 `~/.mdsearch_config.json` 中 `current: true` 的资源 URL，提取「动态ssh映射本地端口」章节的代码块，覆盖 `scripts/sshr`，再执行 `install.sh --force`。

交互式手动更新：

```bash
mds    # 选择资源 -> 输入「动态ssh映射本地端口」-> Enter -> 复制代码块
```

把复制内容粘贴覆盖到 `$SKILL_DIR/scripts/sshr`，再执行 `bash "$SKILL_DIR/scripts/install.sh" --force`。

## 注意事项

- `-H` 的主机必须是 `~/.ssh/config` 中可解析的别名或可达主机；首次使用前确认密钥或密码可用。
- 密码只能通过环境变量 `PASSWORD` 传入；使用密码认证需要 `sshpass`（macOS 可 `brew install sshpass`），否则走密钥认证。
- 自动避让默认关闭；`BOTH` 模式下本地与远端端口不要互相冲突。
- 远程端口占用检测依赖远端 `ss` 命令，远端为 Linux 时才可用；非 Linux 远端请关闭 `--auto-remote-port` 并手动确认端口。
- 补全可按需注册：

```bash
echo 'source <(sshr --completion zsh)' >> ~/.zshrc   # bash 换成 --completion bash 写入 ~/.bashrc
```
