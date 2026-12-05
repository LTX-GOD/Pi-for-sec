#!/bin/sh
# Install this repo into Pi's agent directory as symlinks.
#
#   ./install.sh                 # link into ${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
#   ./install.sh --agent-dir DIR # link into DIR
#   ./install.sh --force         # back up conflicts to *.bak.<timestamp> and replace them
#   ./install.sh --copy-agents-md # copy AGENTS.md instead of skipping when one exists
#   ./install.sh --uninstall     # remove the symlinks this script created
#
# Nothing outside the agent directory is touched. settings.json / mcp.json are never
# written: merge them yourself (see README).

set -eu

REPO_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
AGENT_DIR=${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
FORCE=0
UNINSTALL=0
COPY_AGENTS_MD=0
STAMP=$(date +%Y%m%d%H%M%S)

while [ $# -gt 0 ]; do
  case $1 in
    --agent-dir) shift; [ $# -gt 0 ] || { echo "--agent-dir needs a value" >&2; exit 2; }; AGENT_DIR=$1 ;;
    --agent-dir=*) AGENT_DIR=${1#*=} ;;
    --force) FORCE=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --copy-agents-md) COPY_AGENTS_MD=1 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac
  shift
done

case $AGENT_DIR in
  "~"*) AGENT_DIR=$HOME${AGENT_DIR#\~} ;;
esac

# link <source> <target>
link() {
  src=$1
  dst=$2
  if [ -L "$dst" ]; then
    current=$(readlink "$dst")
    if [ "$current" = "$src" ]; then
      printf '  ok       %s\n' "$dst"
      return 0
    fi
    ln -sfn "$src" "$dst"
    printf '  relinked %s\n' "$dst"
    return 0
  fi
  if [ -e "$dst" ]; then
    if [ "$FORCE" -ne 1 ]; then
      printf '  exists   %s (kept; re-run with --force to back up and replace)\n' "$dst" >&2
      return 1
    fi
    mv "$dst" "$dst.bak.$STAMP"
    printf '  backup   %s -> %s\n' "$dst" "$dst.bak.$STAMP"
  fi
  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
  printf '  linked   %s -> %s\n' "$dst" "$src"
}

unlink_one() {
  dst=$1
  if [ -L "$dst" ]; then
    rm -f "$dst"
    printf '  removed  %s\n' "$dst"
  elif [ -e "$dst" ]; then
    printf '  skip     %s is not a symlink (left alone)\n' "$dst"
  fi
}

TARGETS_AGENTS=$AGENT_DIR/agents/audit
TARGETS_SKILL=$AGENT_DIR/skills/security-audit
TARGETS_WORKFLOWS="$AGENT_DIR/workflows/audit-sweep.js $AGENT_DIR/workflows/audit-verify.js $AGENT_DIR/workflows/audit-runtime-batch.js"

if [ "$UNINSTALL" -eq 1 ]; then
  echo "Removing Pi-for-sec symlinks from $AGENT_DIR"
  unlink_one "$TARGETS_AGENTS"
  unlink_one "$TARGETS_SKILL"
  for t in $TARGETS_WORKFLOWS; do unlink_one "$t"; done
  echo "Done. settings.json / mcp.json / AGENTS.md were not touched."
  exit 0
fi

echo "Repo:      $REPO_DIR"
echo "Agent dir: $AGENT_DIR"
mkdir -p "$AGENT_DIR"

status=0
link "$REPO_DIR/agents/audit" "$TARGETS_AGENTS" || status=1
link "$REPO_DIR/skills/security-audit" "$TARGETS_SKILL" || status=1
for name in audit-sweep.js audit-verify.js audit-runtime-batch.js; do
  link "$REPO_DIR/workflows/$name" "$AGENT_DIR/workflows/$name" || status=1
done

agents_target=$AGENT_DIR/AGENTS.md
if [ -e "$agents_target" ] || [ -L "$agents_target" ]; then
  if [ "$COPY_AGENTS_MD" -eq 1 ]; then
    cp "$agents_target" "$agents_target.bak.$STAMP"
    cp "$REPO_DIR/AGENTS.md" "$agents_target"
    printf '  copied   %s (previous file saved as AGENTS.md.bak.%s)\n' "$agents_target" "$STAMP"
  else
    printf '  exists   %s (kept; compare with %s/AGENTS.md)\n' "$agents_target" "$REPO_DIR"
  fi
else
  cp "$REPO_DIR/AGENTS.md" "$agents_target"
  printf '  copied   %s\n' "$agents_target"
fi

cat <<EOF

Next steps

1. Merge the fields you want from settings.example.json into $AGENT_DIR/settings.json.
   Do not overwrite the file: it also holds your provider, model and UI preferences.
2. If you use the aboutsecurity MCP server, merge mcp.json and export its token:
     export ABOUTSECURITY_TOKEN=<your-token>
3. Restart Pi (or /reload) and check:
     /skill:security-audit
     subagent({ action: "list" })
4. Validate the workflow scripts once:
     subagent({ action: "validate", workflow: "$AGENT_DIR/workflows/audit-sweep.js" })

EOF

exit $status
