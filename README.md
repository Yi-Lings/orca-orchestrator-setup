# Orca & Antigravity Orchestrator 配置指南与一键脚本

用于快速配置 **Google Antigravity** 的 Orchestrator 双模型角色（规划主模型 `planner` + 执行模型 `executor`），并说明 **独立 `agy` CLI**、**Antigravity 桌面客户端** 与 **Orca Chat (`agy acp`)** 三端的生效范围与实测差异。

> 实测环境：`agy 1.6.1` · `Orca 1.4.314` · `Antigravity Desktop 2.42.0` · `Windows PowerShell 5.1`（2026-12）

---

## 1. 一键配置（Quick Start）

默认预设为 **`Neon XHigh`（主模型 `gemini-4-neon-xhigh`）+ `Helium XHigh`（执行模型 `gemini-helium-xhigh`）**。

脚本特性：
- 保留 `settings.json` 中所有已有字段（`title`、`trustedWorkspaces`、`permissions` 等）
- 修改前自动生成带时间戳的 `.bak.<timestamp>` 备份
- **Windows PowerShell 5.1 严格写入无 BOM 的 UTF-8 JSON**（避免 `agy` 解析失败）
- 若目标 JSON 损坏或不是对象，直接报错并跳过，**绝不覆盖原文件**
- 同步更新 `agy` CLI 与 Orca 现有的全部 `agy-sessions/<session-hash>/settings.json`

### Windows (PowerShell 5.1 / 7+)

远程一键执行（默认 `xhigh` 预设）：

```powershell
irm https://raw.githubusercontent.com/Yi-Lings/orca-orchestrator-setup/main/setup-orchestrator.ps1 | iex
```

远程带参数执行（推荐先用 `-DryRun` 预览）：

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Yi-Lings/orca-orchestrator-setup/main/setup-orchestrator.ps1))) -Preset high -DryRun
```

下载后本地执行（如遇执行策略拦截，加上 `-ExecutionPolicy Bypass`）：

```powershell
powershell -ExecutionPolicy Bypass -File .\setup-orchestrator.ps1
powershell -ExecutionPolicy Bypass -File .\setup-orchestrator.ps1 -Preset xhigh -DryRun
powershell -ExecutionPolicy Bypass -File .\setup-orchestrator.ps1 -Reset -DefaultModel clear
```

### macOS / Linux（依赖 `python3`）

远程一键执行（默认 `xhigh` 预设）：

```bash
curl -fsSL https://raw.githubusercontent.com/Yi-Lings/orca-orchestrator-setup/main/setup-orchestrator.sh | bash
```

远程带参数执行（先预览）：

```bash
curl -fsSL https://raw.githubusercontent.com/Yi-Lings/orca-orchestrator-setup/main/setup-orchestrator.sh | bash -s -- --preset high --dry-run
```

本地执行：

```bash
chmod +x ./setup-orchestrator.sh
./setup-orchestrator.sh
./setup-orchestrator.sh --reset --default-model clear
```

### 参数对照表

| PowerShell | Bash | 默认值 | 说明 |
| --- | --- | --- | --- |
| `-Preset <name>` | `--preset <name>` | `xhigh` | 预设：`xhigh` / `high` / `medium` / `low` / `carbon` / `custom` |
| `-Planner <slug>` | `--planner <slug>` | 按预设 | 覆盖规划主模型 slug（`custom` 时必填） |
| `-Executor <slug>` | `--executor <slug>` | 按预设 | 覆盖执行模型 slug（`custom` 时必填） |
| `-DefaultModel <mode>` | `--default-model <mode>` | `keep` | 顶层 `model` 字段策略：`keep`（不动）/ `orchestrator-neon` / `orchestrator-carbon` / `clear`（移除） |
| `-CliOnly` | `--cli-only` | `false` | 仅更新独立 `agy` CLI 的 `settings.json` |
| `-OrcaOnly` | `--orca-only` | `false` | 仅更新 Orca `agy-sessions` 下的 `settings.json` |
| `-DryRun` | `--dry-run` | `false` | 仅预览待变更文件，不写盘、不备份 |
| `-Reset` | `--reset` | `false` | 移除 `orchestrator` 配置块 |
| `-NoBackup` | `--no-backup` | `false` | 跳过创建 `.bak.<timestamp>` 备份 |
| `-SkipVerify` | `--skip-verify` | `false` | 跳过写入后的 `agy -p '/effort'` 启动校验 |
| `-CliSettingsPath <path>` | `--cli-settings <path>` | 自动定位 | 自定义 CLI `settings.json` 路径 |
| `-OrcaSessionsDir <path>` | `--orca-sessions <path>` | 自动定位 | 自定义 Orca `agy-sessions` 目录 |

内置预设一览：

| Preset | `planner` | `executor` |
| --- | --- | --- |
| `xhigh` | `gemini-4-neon-xhigh` | `gemini-helium-xhigh` |
| `high` | `gemini-4-neon-high` | `gemini-helium-high` |
| `medium` | `gemini-4-neon-medium` | `gemini-helium-medium` |
| `low` | `gemini-4-neon-low` | `gemini-helium-low` |
| `carbon` | `gemini-4-carbon-high` | `gemini-helium-high` |

---

## 2. 三端生效范围与实测差异（重要）

| 使用入口 | 配置文件位置 | 配置方式 | `xhigh` 覆盖是否生效 |
| --- | --- | --- | --- |
| **独立 `agy` CLI**（TUI / `-p`） | `~/.gemini/antigravity-cli/settings.json` | 本脚本或 TUI 内 `/model` → Orchestrator 行 | **生效**（直接读取 `orchestrator.planner` / `executor`） |
| **Antigravity 桌面客户端** | `~/.gemini/config/config.json` | 客户端 UI：`Settings -> Models -> Orchestrator Settings` | **生效**（客户端使用内部占位枚举保存，**不建议脚本直写**） |
| **Orca Chat (`agy acp`)** | `%APPDATA%\orca\agy-sessions\<session-hash>\settings.json` | 由 Orca 会话启动时初始化，也可用本脚本同步写入 | **当前版本不生效**（见下方实测说明） |

### Orca Chat (`agy acp`) 实测说明（`agy 1.6.1` + `Orca 1.4.314`）

在 Orca Chat 中选择 `Orchestrator (Neon)`（`gemini-pro-orchestrator-neon`）时：
- `agy acp` 会移除 `thought_level` 选项（`orca agent models --agent antigravity` 亦不暴露独立思考等级）。
- 强制传 `xhigh` 会返回 JSON-RPC 参数错误（`Thinking level "xhigh" is not offered for model "Orchestrator (Neon)"`）。
- 底层始终使用固定的 Orchestrator 预设槽位：规划端为 `Orchestrator (Neon)`、执行端为 `Gemini Helium (Orchestrator)`（会话日志中记为 `gemini-flash-worker-agy`），忽略 `settings.json` 中的 `orchestrator` 与 `config.json` 中的 `orchestratorModel` / `orchestratorExecutorModel` 覆盖。

### 在 Orca 中确实需要 `Extra High` 时的两种替代方案

1. **直接在 Orca Chat 切换单模型**：选择 `Gemini Neon` + `Extra`（或 `Gemini Helium` + `Extra`），不走 Orchestrator 预设。
2. **在 Orca 终端标签页运行独立 `agy` TUI**：执行 `agy --model gemini-pro-orchestrator-neon`，该路径会直接读取本脚本写入的 `~/.gemini/antigravity-cli/settings.json` 中的 `xhigh` 角色配置。

---

## 3. 手动配置与路径参考

### 三平台默认路径

| 平台 | `agy` CLI `settings.json` | Orca `agy-sessions` 目录 |
| --- | --- | --- |
| **Windows** | `%USERPROFILE%\.gemini\antigravity-cli\settings.json` | `%APPDATA%\orca\agy-sessions\<session-hash>\settings.json` |
| **macOS** | `~/.gemini/antigravity-cli/settings.json` | `~/Library/Application Support/orca/agy-sessions/<session-hash>/settings.json` |
| **Linux** | `~/.gemini/antigravity-cli/settings.json` | `${XDG_CONFIG_HOME:-~/.config}/orca/agy-sessions/<session-hash>/settings.json` |

### 最小 `settings.json` 示例

只添加或修改 `orchestrator` 对象即可，**保留原有的 `title`、`trustedWorkspaces` 等字段**（不要覆盖整个文件）：

```json
{
  "orchestrator": {
    "planner": "gemini-4-neon-xhigh",
    "executor": "gemini-helium-xhigh"
  }
}
```

### `agy 1.6.1` 可用模型 Slug 速查表

| 系列 | 模型 Slug | 显示名称 |
| --- | --- | --- |
| **Neon** | `gemini-4-neon-low` / `medium` / `high` / `xhigh` | Gemini Neon (Low / Medium / High / XHigh) |
| **Carbon** | `gemini-4-carbon-low` / `medium` / `high` | Gemini Carbon (Low / Medium / High) |
| **Helium** | `gemini-helium-low` / `medium` / `high` / `xhigh` | Gemini Helium (Low / Medium / High / XHigh) |
| **Hydrogen** | `gemini-4-hydrogen-low` / `medium` / `high` / `xhigh` | Gemini Hydrogen (Low / Medium / High / XHigh) |
| **Orchestrator 预设** | `gemini-pro-orchestrator-neon` / `gemini-pro-orchestrator` | Orchestrator (Neon) / Orchestrator (Carbon) |
| **Claude Opus 5.5** | `claude-opus-5-5-low` / `medium` / `high` | Claude Opus 5.5 (Low / Medium / High) |
| **Claude Sonnet 5.5** | `claude-sonnet-5-5-low` / `medium` / `high` | Claude Sonnet 5.5 (Low / Medium / High) |

> 说明：`gemini-pro-orchestrator-neon` 与 `gemini-pro-orchestrator` 用于顶层 `model` 或 `--model` 启动参数；`orchestrator.planner` 与 `orchestrator.executor` 应填入上表中的具体单模型 slug（如 `gemini-4-neon-xhigh`、`gemini-helium-xhigh`）。

---

## 4. 配置验证命令

```powershell
# 查看当前账号可用模型 slug
agy models

# 查看 Orca 识别到的 Antigravity 模型列表
orca agent models --agent antigravity

# 验证 CLI 能正常加载 settings.json 并启动 Orchestrator
agy -p '/effort' --model gemini-pro-orchestrator-neon --output-format json

# 查看账号配额使用情况
agy usage
```

---

## 5. 附录：Orca 算力脉冲（Token Pulse）模型显示与费用说明

- **旧版（`<= 0.2.12`）将 Orchestrator 显示为 `gemini-3-pro`**：升级插件即可修复模型识别与 `agy-sessions` 扫描：
  ```powershell
  orca plugin update wilsonliu123.token-pulse
  ```
  升级到 `>= 0.3.1` 后，Orchestrator 会话会正常显示为 `gemini-pro-orchestrator-neon` 与 `gemini-flash-worker-agy`。
- **关于 `v0.3.1` 的 Orchestrator 定价归因问题**：已向上游提交 [Issue #44](https://github.com/wilsonliu123/orca-token-used/issues/44) 与修复 [PR #45](https://github.com/wilsonliu123/orca-token-used/pull/45)。若你本地加载了 dev 修复版，待上游合并并发布新版后，可用以下命令切回官方插件并正常升级（不影响后续更新）：
  ```powershell
  orca plugin dev unload <local-path-to-orca-token-used>
  orca plugin enable wilsonliu123.token-pulse; orca plugin update wilsonliu123.token-pulse
  ```

---

## 6. 常见问题与回滚

1. **PowerShell 报“因为在此系统上禁止运行脚本”**
   使用单次绕过执行策略即可，无需修改系统策略：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\setup-orchestrator.ps1
   ```
2. **为什么不建议用 PowerShell 5.1 的 `Set-Content -Encoding UTF8` 手写 `settings.json`？**
   PowerShell 5.1 的 `-Encoding UTF8` 默认写入 UTF-8 BOM（`EF BB BF`），部分 JSON 解析器会报错。本脚本统一使用 `[System.Text.UTF8Encoding]::new($false)` 写入无 BOM UTF-8，且使用 `-Depth 20` 防止深层嵌套字段被截断。
3. **如何撤销配置或恢复备份？**
   - 移除 `orchestrator` 块：运行 `.\setup-orchestrator.ps1 -Reset`（或 `./setup-orchestrator.sh --reset`）。
   - 完整还原到修改前：将同目录下对应的 `settings.json.bak.<timestamp>` 覆盖回 `settings.json`。

---

## License

[MIT](./LICENSE)
