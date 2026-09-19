#!/usr/bin/env bash
# install.sh — install cxp (codexpool) and the codex shim.
# Idempotent, $HOME-relative, copies nothing secret.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
POOL="$HOME/.codexpool"

# 1. pick a PATH dir for the `cxp` CLI
BINDIR="$HOME/bin"
[ -d "$BINDIR" ] || BINDIR="/usr/local/bin"
mkdir -p "$BINDIR" "$POOL/bin"

# 2. install the canonical proxy/CLI and bridge
# One file: the CLI is a symlink to the agent, so a proxy started from either
# resolves to the same realpath and is recognized — a copy here made `cxp
# restart` and the next launch each spawn a proxy (two token refreshers).
install -m 0700 "$HERE/cxp"        "$POOL/cxp-agent"
ln -sfn "$POOL/cxp-agent"          "$BINDIR/cxp"
install -m 0700 "$HERE/cxp-bridge" "$POOL/cxp-bridge"
echo "installed: $BINDIR/cxp, $POOL/cxp-agent, $POOL/cxp-bridge"

# 3. the codex shim — routes model-running `codex` calls through the pool,
#    while auth/meta subcommands go straight to the real codex. Resolves the
#    real codex by PATH, skipping this shim's own dir (no recursion).
cat > "$POOL/bin/codex" <<'SHIM'
#!/bin/zsh
# Transparent `codex` shim (cxp pool). Routes model runs through the pool so the
# supervised proxy is the only token refresher; auth/meta go to the real codex.
REAL_CODEX=""
for d in ${(s/:/)PATH}; do
  [[ "$d" == "$HOME/.codexpool/bin" ]] && continue
  # cmux's tab shim and app-bundle wrapper resolve `codex` back to this shim;
  # picking either loops shim -> cxp -> cmux -> shim until exec fails E2BIG.
  [[ "$d" == *cmux-cli-shims* || "$d" == */cmux.app/* ]] && continue
  if [[ -x "$d/codex" ]]; then REAL_CODEX="$d/codex"; break; fi
done
[[ -z "$REAL_CODEX" ]] && { print -u2 "cxp shim: real codex not found on PATH"; exit 127; }
CXP_AGENT="$HOME/.codexpool/cxp-agent"
case "${1:-}" in
  login)
    [[ -x "$CXP_AGENT" ]] && exec "$CXP_AGENT" login "${@:2}"
    exec "$REAL_CODEX" "$@" ;;
  logout|--version|-V|--help|-h|mcp|completion)
    exec "$REAL_CODEX" "$@" ;;
esac
# No boundary matching here: repo -> account pins live in cxp (pins.json).
[[ -x "$CXP_AGENT" ]] && exec "$CXP_AGENT" __codex "$@"
exec "$REAL_CODEX" "$@"
SHIM
chmod 0755 "$POOL/bin/codex"
echo "installed: $POOL/bin/codex (shim)"

# 4. interactive shortcuts share the canonical Codex defaults and pool preset.
cat > "$BINDIR/codxh" <<'SHIM'
#!/bin/sh
exec "$HOME/.codexpool/cxp-agent" "$@"
SHIM
cat > "$BINDIR/codsol" <<'SHIM'
#!/bin/sh
exec "$HOME/.codexpool/cxp-agent" -m gpt-5.6-sol "$@"
SHIM
chmod 0755 "$BINDIR/codxh" "$BINDIR/codsol"
echo "installed: $BINDIR/codxh, $BINDIR/codsol"

cat <<EOF

cxp installed. Next:
  pip install -r "$HERE/requirements.txt"     # aiohttp (bridge is stdlib-only)
  export PATH="$POOL/bin:\$PATH"               # so the codex shim wins (add to your rc)
  cxp login                                    # add accounts via OAuth (repeat per account)
  cxp install-agent                            # launchd keepalive
  cxp status                                   # verify
EOF
