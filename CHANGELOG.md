# Changelog

## [1.2.0] - 2026-12-05

Portability pass so the repo works as a standalone public repository.

- Replace every hardcoded `/Users/zsm/...` path with `<agent-dir>` placeholders and
  `${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}` shell expansion; document that workflow paths must be
  absolute because `~` is not expanded.
- `mcp.json`: read the aboutsecurity bearer token from `${ABOUTSECURITY_TOKEN}` instead of a literal;
  add the JSON schema reference.
- Replace the personal `settings.json` with `settings.example.json` containing only the portable
  fields (packages, subagent budget, codemode); `settings.json` is now gitignored.
- `AGENTS.md`: mark the tool-routing section as optional machine-specific configuration.
- Add `docs/architecture.md` (component layers, write authority, run lifecycle, finding state machine,
  workflow internals, artifact layout, failure semantics) plus a condensed architecture section in the
  README.
- Add `install.sh` (symlink install, `--force`, `--copy-agents-md`, `--uninstall`), `package.json`
  with a test script, `.gitignore`, `LICENSE` (MIT) and `THIRD_PARTY_NOTICES.md`.
- Add CI running the validator test suites on Node 20 and 22.
- Fix an inconsistency: `audit-synthesizer` now writes `report/report.md` and `report/findings.json`,
  matching the workspace bootstrap and the validator commands that already used `report/`.

## [1.1.0]

- Rescue lanes for killed children, `lost_blocks` / `lost_stages` / `no_verdict` reconciliation.
