#!/bin/sh
# Project-scoped Ruflo entry point. Never run "ruflo init" over project files.
set -eu
umask 077
here=$(CDPATH='' cd "$(dirname "$0")" && pwd)
profile=$(cat "$here/ruflo.profile")
version=3.87.0
action=${1:-status}
fail() { echo "Ruflo: $*" >&2; exit 1; }

case "$profile" in
  off) case "$action" in
    setup|status) echo "Ruflo disabled"; exit 0 ;;
    *) fail "disabled in .devcontainer/ruflo.profile" ;;
  esac ;;
  minimal) limit=0 ;;
  balanced) limit=4 ;;
  advanced) limit=8 ;;
  *) fail "invalid profile: $profile" ;;
esac

root="$HOME/.ruflo-project"
if [ "$action" = setup ]; then
  if [ -d "$root" ] && [ ! -w "$root" ]; then
    sudo chown -R "$(id -u):$(id -g)" "$root"
  fi
  mkdir -p "$root/home" "$root/state"
fi
node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 22 ? 0 : 1)' 2>/dev/null ||
  fail "select Node 22 or 24 and run make ruflo-setup"
prefix="$root/cli-$version-$(node -p 'process.arch+"-"+process.versions.modules')"
cli="$prefix/node_modules/.bin/ruflo"
ready() {
  [ -x "$cli" ] && [ "$("$cli" --version)" = "ruflo v$version" ] &&
    (cd "$prefix" && node -e 'require("better-sqlite3")(":memory:").close()') 2>/dev/null
}

if [ "$action" = setup ]; then
  command -v npm >/dev/null || fail "npm is required"
  mkdir -p "$prefix"
  cd "$prefix"
  if ! ready; then
    npm install --prefix "$prefix" --ignore-scripts --no-audit --no-fund --save-exact "ruflo@$version"
    # Only the native SQLite binding needs its installer. Avoid plugin postinstalls.
    sqlite=$(node -p 'require("better-sqlite3/package.json").version')
    npm rebuild --prefix "$prefix" "better-sqlite3@$sqlite"
    ready || fail "CLI or native SQLite unavailable"
  fi
  action=status
fi

if [ "$action" = status ]; then
  echo "Ruflo $version | profile=$profile | swarm limit=$limit"
  ready || fail "run make ruflo-setup"
  exit 0
fi
[ -x "$cli" ] || fail "run make ruflo-setup"
cd "$root/state"
tools=memory_store,memory_retrieve,memory_search
if [ "$limit" -gt 0 ]; then tools="$tools,hooks_route"; fi
case "$action" in
  mcp) set -- mcp start ;;
  store) [ "$#" = 3 ] || fail "store KEY VALUE"
    set -- memory store --key "$2" --value "$3" --no-embedding --require-native --path .swarm/agentdb-memory.db ;;
  get) [ "$#" = 2 ] || fail "get KEY"
    set -- memory retrieve --key "$2" --path .swarm/agentdb-memory.db ;;
  route|swarm|progress)
    [ "$limit" -gt 0 ] || fail "select balanced or advanced"
    case "$action" in
      route) [ "$#" = 2 ] || fail "route TASK"
        set -- hooks route --task "$2" ;;
      swarm) set -- swarm init --topology hierarchical --max-agents "$limit" ;;
      progress) set -- swarm status ;;
    esac ;;
  *) fail "use setup, status, mcp, store, get, route, swarm or progress" ;;
esac
# Do not forward project tokens, CLI credentials or ambient provider settings.
exec env -i PATH="$PATH" HOME="$root/home" RUFLO_DAEMON_AUTOSTART=0 \
  RUFLO_AUTO_UPDATE=false CLAUDE_FLOW_AUTO_UPDATE=false CLAUDE_FLOW_MCP_TOOLS="$tools" \
  "$cli" "$@"
