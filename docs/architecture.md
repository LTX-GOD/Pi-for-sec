# Architecture

How the pieces of this repo fit together at runtime: who decides, who reads, who writes, and what
makes a run acceptable at the end.

This is the design view. Operational detail lives in the skill itself:

| Question | Read |
|---|---|
| How do I run an audit? | [`skills/security-audit/SKILL.md`](../skills/security-audit/SKILL.md), [`playbooks.md`](../skills/security-audit/playbooks.md) |
| What does a finding look like? | [`finding-contract.md`](../skills/security-audit/finding-contract.md), [`finding-schema.json`](../skills/security-audit/finding-schema.json) |
| How is coverage recorded? | [`coverage-ledger.md`](../skills/security-audit/coverage-ledger.md) |
| What may touch Docker? | [`docker-policy.md`](../skills/security-audit/docker-policy.md) |
| How do the scripts behave? | [`workflow-usage.md`](../skills/security-audit/workflow-usage.md) |

## What this repo actually is

Not a program. It is a layer of configuration that Pi loads at startup:

```text
<agent-dir>/                     ${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
├── agents/audit/*.md            12 subagent definitions (frontmatter + system prompt)
├── skills/security-audit/       one skill: supervisor instructions + contract + knowledge + validators
├── workflows/*.js               three stored fan-out scripts, invoked by absolute path
├── AGENTS.md                    global behavioural rules inherited by every agent
├── settings.json                personal: provider, model, UI, package list
└── mcp.json                     aboutsecurity knowledge base (token from env)
```

Nothing here executes on its own. There is no daemon, no server, no CLI. Every action is a `subagent`
call the parent Pi session makes after the operator asked for an audit.

## Component map

```text
                        ┌──────────────────────────────┐
        user request ──►│ supervisor (parent session)   │
                        │ skill: security-audit         │
                        │ owns: routing, gates, ledger, │
                        │        terminal statuses      │
                        └───────┬──────────────┬────────┘
                                │              │
              direct dispatch   │              │  mechanical fan-out
                                ▼              ▼
                    ┌───────────────────┐  ┌──────────────────────────┐
                    │ audit agents      │  │ workflows/*.js           │
                    │ 12 definitions    │  │ sweep / verify / runtime │
                    └─────────┬─────────┘  └────────────┬─────────────┘
                              │                          │ launches children
                              │                          ▼
                              │              ┌──────────────────────────┐
                              └─────────────►│ child agent runs         │
                                             │ structured_output only   │
                                             └────────────┬─────────────┘
                                                          │ artifacts
                                                          ▼
                                             ./tmp/security-audit/<runId>/
```

Two layers, deliberately separate:

- **Control plane — the supervisor.** Decides scope, threat model, block split, dispatch target, how
  many waves, when to escalate to `audit-arbiter`, when to stop, and what the terminal status of each
  finding is. Its judgment is not encoded in any script.
- **Data plane — agents and workflows.** Agents read code and return structured verdicts. Workflows
  launch agents in a fixed shape and reconcile their output. Neither one makes a security decision
  the supervisor has not authorised.

A workflow that produced findings has done fan-out, nothing else. The supervisor still has to read
the artifacts and advance each finding through the gates.

## Agent roles

Twelve definitions in `agents/audit/`. The split is by *question asked*, not by file type.

| Agent | Question | Tools | Writes |
|---|---|---|---|
| `audit-navigator` | What is the stack, the entrypoints, the trust boundaries; how do we split the repo? | read/grep/find/ls | nothing |
| `audit-static` | Does this block have a defect? | read/grep/find/ls | nothing |
| `audit-authz` | Can a principal do something it should not? | read/grep/find/ls | nothing |
| `audit-input` | Can attacker-controlled data reach a dangerous sink? | read/grep/find/ls | nothing |
| `audit-config` | Do config, secrets, deps, container, CI undermine the code? | read/grep/find/ls | nothing |
| `audit-environment` | Build and own the isolated runtime the probes need | + bash | workspace `/env/` |
| `audit-runtime` | Can this specific question be proven by executing? | + bash, read-only to source | nothing |
| `audit-evidence` | Do the citations and the flow actually hold? | read/grep/find/ls | nothing |
| `audit-cross` | Can this finding be refuted, or does it generalise? | read/grep/find/ls | nothing |
| `audit-arbiter` | Which of two incompatible verdicts is right? | read/grep/find/ls | nothing |
| `audit-synthesizer` | What is the report, deduplicated and ranked? | + write | workspace `/report/`, `MEMORY.md` |
| `audit-fixer` | What is the minimal remediation for an approved finding? | + bash, edit, write | source code |

Write authority is the strongest boundary in the system, enforced two ways: `tools:` in the
frontmatter, and `acceptanceRole`/`systemPromptMode` so a read-only agent cannot silently acquire a
shell. Nine of the twelve cannot modify anything. The exceptions are surgical: environment files, the
report, and an explicitly approved fix. Only `audit-environment` may start containers; only
`audit-fixer` may change source, and only after the supervisor approves it.

All agents share one contract: the finding object in `finding-contract.md`. That contract is why
cross-agent verification means anything — an auditor, a gate, and a refuter are all arguing about
the same fields.

## Run lifecycle

```text
bootstrap ─► map ─► sweep (waves) ─► verify ─► [runtime] ─► [arbitrate] ─► synthesize ─► gates
   │            │        │              │          │             │            │            │
   │            │        └─ ledger ─────┴──────────┴─────────────┴────────────┘            │
   │            │           updated after every wave / batch / verdict                    │
   └─ contract ─┘                                                                         └─ two validators must pass
      + budget
```

1. **Bootstrap.** Confirm the cwd is the target repo, pick a `runId`, create
   `./tmp/security-audit/<runId>/`, agree scope / threat model / depth / Docker permission / budget
   with the user, and seed the coverage ledger.
2. **Map.** `audit-navigator` returns entrypoints, trust boundaries and a block map. The supervisor
   turns that into ledger entries — every in-scope path gets at least one block.
3. **Sweep.** `audit-sweep.js` runs one auditor per block, 4–6 at a time, p0 first. After each wave
   the supervisor records coverage and findings in the ledger and re-tags the remaining blocks if the
   map changed.
4. **Verify.** `audit-verify.js` runs one lane per finding: `audit-evidence`, then `audit-cross` for
   everything above `low`. Conflicts go to `audit-arbiter`; they are never averaged by the supervisor.
5. **Runtime (optional).** Only when questions cannot be settled statically: `audit-environment`
   starts the isolated stack, `audit-runtime-batch.js` probes it serially, `audit-environment` tears it
   down. Skipped entirely when static evidence is decisive.
6. **Synthesize.** `audit-synthesizer` deduplicates by fingerprint, ranks by reachability and blast
   radius, writes `report/report.md` and `report/findings.json`, and curates `MEMORY.md`.
7. **Gates.** Both validators must pass. A run that cannot pass is reported as incomplete with the
   gaps disclosed — never as "fully audited".

## Finding lifecycle

Agents propose; only the supervisor promotes. The state machine is in `finding-contract.md`; the
enforceable edges are these:

| Transition | Requires |
|---|---|
| `candidate → evidence-reviewed` | `audit-evidence` verdict `supported` with citations that resolve |
| `evidence-reviewed → cross-audited` | `audit-cross` verdict `confirmed`, or an explicit low/info skip decision |
| `any → confirmed` | evidence review + cross-audit + an explicit runtime decision when `needs_runtime` is true |
| `any → rejected` | code evidence that refutes the claim ("could not reproduce" is `uncertain`, not `rejected`) |
| `any → uncertain` | a stated settling fact: `blocked_on`, `runtime_question`, or `notes` |
| `confirmed → approved-for-fix → fixed → reverified` | explicit approval, then a fix, then the attack path re-tested |

Two structural rules make the set self-consistent: findings are matched by `fingerprint` (root cause),
not title, and at most one live finding may hold a given fingerprint — otherwise the validator rejects
the collection.

## Workflow internals

Three scripts, because these are the only shapes that repeat across runs. Everything else is a direct
`subagent` call by the supervisor.

| | `audit-sweep.js` | `audit-verify.js` | `audit-runtime-batch.js` |
|---|---|---|---|
| Fan-out shape | `runs.all`: one child per block | `runs.lanes`: one lane per finding, stages in order | `runs.all` when `parallel: true`, `runs.run` in a serial loop otherwise |
| Concurrency | up to 24 blocks per call | up to 16 lanes per call | up to 20 questions per call |
| Children | any auditor agent (`agent` per block, default `audit-static`) | `audit-evidence`, then `audit-cross` | `audit-runtime` |
| Writes | `findings/<blockId>.json` | `findings/verify/<key>.{evidence,cross}.json` | `evidence/<key>.runtime.json` |
| Budget | 40 min deadline, checkpoint steer at 35 min | same per stage | same per probe |
| On a dead child | relaunch once as a "convert what you have" rescue → `findings/<blockId>.rescue.json` | per-stage rescue; a rescued evidence gate may answer `insufficient` | rescue must answer `inconclusive` or `blocked` |
| Still missing | `lost_blocks[]`, `ok: false` | `lost_stages[]`, `needs_supervisor` | `no_verdict[]` |
| Decides status? | no — output is `candidate` | no — it returns verdicts | no — it returns verdicts |

The scripts return **evidence plus a machine-readable list of what failed**, never a conclusion. Each
has a hard cap and reports the overflow (`blocks_skipped`, extra lanes, extra questions) so the
supervisor can write a truthful coverage statement instead of silently dropping work.

Why not one script for the whole audit: the interesting decisions are between stages — the next wave's
block split depends on the last wave's findings, runtime is only worth starting once ≥3 questions are
blocked, and a conflict needs an arbiter, not another fan-out. Encoding those in a script would mean
guessing before seeing the results.

## Failure semantics

The design assumption is that children die. Long tool calls cannot be interrupted by a steer, so a
deadline is a soft guarantee.

- **A child without a contract-shaped `structured_output` produced nothing.** No output means unknown
  coverage, never a clean block.
- **Rescue lowers nothing.** A rescued finding is still `candidate` and still owes evidence and
  cross-audit. A rescued evidence stage answering `insufficient` is a real result. A rescued probe
  answering `inconclusive` is *not* "not reproducible".
- **The validators cannot see a timeout.** That reconciliation is the supervisor's job: `lost_blocks`,
  `lost_stages` and `no_verdict` each become `failed` or `deferred` ledger entries with a reason.
- **A run ends in one of two states:** both validators pass, or the run is declared incomplete with
  the gaps in the report's first section. There is no third "we looked at everything".

## Artifact layout

Everything a run produces lands inside the target repo, under one directory per run:

```text
./tmp/security-audit/<runId>/
├── coverage-ledger.json        supervisor only: blocks, statuses, coverage, reasons
├── scope/                      navigator output: stack, entrypoints, block map
├── findings/
│   ├── <blockId>.json          one file per swept block (contract-shaped, status: candidate)
│   ├── <blockId>.rescue.json   written when a block needed a rescue pass
│   └── verify/
│       ├── <findingId>.evidence.json
│       └── <findingId>.cross.json
├── evidence/
│   └── <findingId>.runtime.json  probe transcripts + verdicts, credentials redacted
├── env/
│   └── environment.json         image/port/tenant manifest from audit-environment
└── report/
    ├── report.md               human report, coverage section first
    └── findings.json           consolidated machine-readable set
```

Two properties worth keeping: the workspace is disposable (nothing in the repo depends on it), and the
ledger is single-writer (the supervisor). Agent output is always an *input* to the ledger, never a
ledger edit.

## Validation gates

Two zero-dependency Node scripts turn the two contracts into facts. They are also the repo's only
executable surface, and the only part covered by CI.

| Script | Enforces |
|---|---|
| `validate-findings.cjs` | finding shape and enums; `confirmed` needs evidence + cross (or a low/info skip) + a runtime decision when required; `rejected` needs refutation; `uncertain` needs a settling fact; unique ids; one live finding per fingerprint; quotes ≤ 600 chars |
| `validate-coverage-ledger.cjs` | every in-scope path has a block; `covered`/`candidate` blocks cite read files; `deferred`/`failed`/`out_of_scope` have reasons; ledger and findings collections agree |

Both accept a file or the findings directory, print all errors to stderr, and exit 1. Their suites
(`*.test.cjs`) run in CI on Node 20 and 22.

## Why the supervisor is a model, not a script

The repo makes one bet: the parts that need judgment are the parts that change per target. Block
splitting, dispatch choice, escalation, and "is this proven enough to ship" are not
parameterisable — they depend on what the last wave found. The mechanical parts (fan-out, deadlines,
rescue, artifacts) are worth freezing into scripts because their shape never changes.

So the invariant is: **scripts produce artifacts, agents produce verdicts, the supervisor produces
decisions, and validators check the decisions against the artifacts.** If you extend this repo, keep
new automation on the artifact side of that line.

## Extending

- **New auditor** — add `agents/audit/audit-<name>.md` modelled on `audit-input.md`, keep it read-only,
  and give it a distinct question. Route to it from the table in `SKILL.md`; do not fork the contract.
- **New workflow** — only when a new *shape* repeats. Validate before use:
  `subagent({ action: "validate", workflow: "<agent-dir>/workflows/<name>.js" })`.
- **Different models** — `settings.json` (`defaultProvider`, `defaultModel`, `subagents.defaultModel`).
  The repo ships no provider default on purpose.
- **Project-specific rules** — the target repo's `.pi/agents/` and `.pi/settings.json` override this
  global layer. Do not edit the global config to fit one project.
- **Changing the contract** — update `finding-contract.md`, `finding-schema.json`, both validators and
  their tests in the same commit; agents read the contract, so a half-updated contract silently
  weakens every gate.
