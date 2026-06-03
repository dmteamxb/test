#!/bin/bash
# SessionStart hook: clone and build apache/superset so the project is ready
# to run as soon as a Claude Code on the web session starts.
#
# - Python backend is always built (fatal on failure).
# - Frontend bundle is attempted; it requires cdn.sheetjs.com (the xlsx
#   dependency tarball). If the network policy blocks that host the frontend
#   step is skipped with a clear warning instead of failing session startup.
set -uo pipefail

# Only run inside Claude Code on the web (remote) sessions.
if [ "${CLAUDE_CODE_REMOTE:-}" != "true" ]; then
  exit 0
fi

SUPERSET_DIR="${CLAUDE_PROJECT_DIR:-$PWD}/../superset"

# --- Clone (idempotent) ---
if [ ! -d "$SUPERSET_DIR/.git" ]; then
  echo "[session-start] Cloning apache/superset ..."
  git clone --depth 1 https://github.com/apache/superset.git "$SUPERSET_DIR" || {
    echo "[session-start] ERROR: clone failed" >&2
    exit 1
  }
else
  echo "[session-start] superset already cloned, updating ..."
  git -C "$SUPERSET_DIR" pull --ff-only || true
fi

cd "$SUPERSET_DIR"

# --- Python backend (fatal on failure) ---
echo "[session-start] Building Python backend ..."
if [ ! -d venv ]; then
  python3 -m venv venv
fi
PIP="$SUPERSET_DIR/venv/bin/pip"

set -e
"$PIP" install --upgrade pip setuptools wheel
# Pinned, tested dependency set (e.g. numpy==1.26.4; loose pins otherwise pull
# numpy 2.x, which breaks code using the removed np.product).
"$PIP" install -r requirements/base.txt
# Install the local superset-core editable WITHOUT deps so pip does not pull the
# incompatible apache-superset-core from PyPI (the repo wires it via uv sources).
"$PIP" install --no-deps -e ./superset-core -e .
set +e

echo "[session-start] Backend ready:"
"$SUPERSET_DIR/venv/bin/superset" version 2>/dev/null | tail -3 || true

# --- Frontend bundle (resilient: needs cdn.sheetjs.com) ---
echo "[session-start] Building frontend assets ..."
if (cd superset-frontend && npm install --no-audit --no-fund && npm run build); then
  echo "[session-start] Frontend build complete."
else
  echo "[session-start] WARNING: frontend build did not complete." >&2
  echo "[session-start] This usually means the network policy blocks" >&2
  echo "[session-start] cdn.sheetjs.com (the xlsx dependency tarball)." >&2
  echo "[session-start] Allow that host, then rerun 'npm install && npm run build'" >&2
  echo "[session-start] in $SUPERSET_DIR/superset-frontend." >&2
fi

echo "[session-start] Done."
exit 0
