# Pi-for-sec

个人维护的 Pi agent 配置包，目前仅开源代码审计skill及目前使用的插件

## 内容

| 路径 | 说明 |
|---|---|
| `agents/audit/` | 12 个审计子 agent：`navigator` / `static` / `authz` / `input` / `config` / `runtime` / `evidence` / `cross` / `arbiter` / `synthesizer` / `environment` / `fixer` |
| `skills/security-audit/` | 编排技能：`SKILL.md`、finding 契约与 JSON schema、覆盖账本、11 类攻击面知识、playbooks、Docker 运行时策略、两个校验脚本及其测试 |
| `workflows/` | 3 个 fan-out 脚本：`audit-sweep.js`（并行块审计）、`audit-verify.js`（证据门 + 对抗复核）、`audit-runtime-batch.js`（批量动态验证） |
| `AGENTS.md` | 全局行为规则模板：uv / pnpm、工具路由、安全查询必须先查知识库、产物写 `./tmp/` |
| `settings.example.json` | 需要合并进个人 `settings.json` 的字段（插件包、subagent 预算、`codemode`） |
| `docs/architecture.md` | 设计视图：组件分层、agent 职责与写权限、运行生命周期、finding 状态机、workflow 内部结构、产物目录、失败语义 |
| `install.sh` | 把 `agents/` `skills/` `workflows/` 软链进 Pi agent 目录，可 `--uninstall` |

## 安装

```bash
git clone https://github.com/LTX-GOD/Pi-for-sec.git
cd Pi-for-sec
./install.sh                     # 软链到 ${PI_CODING_AGENT_DIR:-~/.pi/agent}
./install.sh --agent-dir /path   # 或指定目录
./install.sh --force             # 目标已存在时先备份为 *.bak.<时间戳> 再替换
./install.sh --uninstall         # 移除本脚本创建的软链
```

### 路径约定

文档里的 `<agent-dir>` 指 Pi 的 agent 目录：`${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}`。

workflow 的 `workflow:` 参数必须是**绝对路径**——它不展开 `~`，含 `/` 的字符串才会被当文件读取。
shell 片段里用 `"${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/..."` 自行展开。

## 架构（简版）

```text
               ┌────────────────────────────────┐
  审计请求 ───► │ supervisor（父会话）            │
               │ skill: security-audit           │
               │ 决策 / 门禁 / 账本 / 终态判定   │
               └───────┬───────────────┬────────┘
                       │ 直接派发      │ 机械 fan-out
                       ▼               ▼
              agents/audit/*.md   workflows/*.js
              （12 个定义）        （sweep / verify / runtime）
                       └──────► 子 agent 运行 ◄──┘
                                     │ 只返回 structured_output
                                     ▼
                       ./tmp/security-audit/<runId>/
```

四类角色，不互相越界：

- **supervisor 出决策**：范围、威胁模型、block 切分、路由、升级到 arbiter、什么时候停、每条 finding 的终态。
- **agent 出判定**：只读代码 / 只做动态验证，按 `finding-contract.md` 的格式返回结论；12 个里 9 个连
  shell 都没有。
- **workflow 只做扇出**：固定形状的并行、超时、rescue、产物落盘；它不设状态，也不下结论。
- **validator 把契约变成事实**：`validate-findings.cjs` + `validate-coverage-ledger.cjs` 都不过就不算完成。

不变式一句话：**脚本产产物，agent 产判定，supervisor 产决策，validator 拿产物校验决策。**

完整版（agent 职责表、finding 状态机的每条边、三个 workflow 的输入输出与救援行为、产物目录树、失败语义、扩展指南）见 [`docs/architecture.md`](docs/architecture.md)。

## 许可

MIT，见 `LICENSE`。

## 免责声明

仅用于自有资产与已获授权的测试目标。使用者自负法律责任。