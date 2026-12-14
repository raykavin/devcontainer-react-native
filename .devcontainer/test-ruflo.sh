#!/bin/sh
# Run from the repository root. No Docker, network, model or credentials needed.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp .devcontainer/ruflo.sh "$tmp/"
cd "$tmp"
export HOME="$tmp/home"
run() { sh ./ruflo.sh "$@"; }
reject() { if run "$@" 2>/dev/null; then echo "Unexpected success: $*"; exit 1; fi; }

echo off > ruflo.profile
run setup
reject mcp
test ! -e "$HOME"
echo invalid > ruflo.profile
reject setup

# Emulate the CLI boundary to inspect exact arguments and environment.
echo minimal > ruflo.profile
reject status
version=$(sed -n 's/^version=//p' ruflo.sh)
bin="$HOME/.ruflo-project/cli-$version-$(node -p 'process.arch+"-"+process.versions.modules')/node_modules/.bin"
mkdir -p "$bin" "$HOME/.ruflo-project/state"
cat > "$bin/ruflo" <<'CLI'
#!/bin/sh
set -eu
test "$RUFLO_DAEMON_AUTOSTART" = 0
test "$RUFLO_AUTO_UPDATE" = false
test -z "${TEST_SECRET:-}"
test "$PWD" = "${HOME%/home}/state"
printf '%s\n' "$*" "$CLAUDE_FLOW_MCP_TOOLS"
CLI
chmod +x "$bin/ruflo"
export TEST_SECRET=private
reject route task
reject swarm
test "$(run mcp | tail -1)" = memory_store,memory_retrieve,memory_search
run store example 'two words' | grep -F -- '--require-native --path .swarm/agentdb-memory.db'
run get example | grep -F -- '--path .swarm/agentdb-memory.db'
for pair in balanced:4 advanced:8; do
  echo "${pair%:*}" > ruflo.profile
  run mcp | grep -F hooks_route
  run route 'test API' | grep -F 'hooks route --task test API'
  run swarm | grep -F -- "--max-agents ${pair#*:}"
done
echo off > ruflo.profile
reject mcp
test -x "$bin/ruflo"
echo 'Profile checks passed'
