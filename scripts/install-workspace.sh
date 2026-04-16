#!/usr/bin/env sh
# install-workspace.sh — works from a local clone OR via curl pipe
#
# Clone usage:
#   ./scripts/install-workspace.sh --target openclaw [options]
#
# curl usage (no clone needed):
#   curl -fsSL https://raw.githubusercontent.com/cj-wang-sowork/openclaw-workspace-sowork/main/scripts/install-workspace.sh \
#     | sh -s -- --target openclaw [options]
set -eu

# ── GitHub coordinates (used in remote/curl mode) ────────────────────────────
GITHUB_OWNER="cj-wang-sowork"
GITHUB_REPO="openclaw-workspace-sowork"
GITHUB_REF="main"

# ── runtime state ─────────────────────────────────────────────────────────────
TARGET=""
DEST=""
FORCE=0
REPO_ROOT=""      # set by _init_repo_root below
_TMPDIR=""        # non-empty only in remote mode; cleaned up on exit

# ── cleanup trap ──────────────────────────────────────────────────────────────
_cleanup() {
  [ -z "$_TMPDIR" ] || rm -rf "$_TMPDIR"
}
trap _cleanup EXIT INT TERM

# ── helpers ───────────────────────────────────────────────────────────────────
usage() {
  cat <<'EOF'
Usage (from a clone):
  ./scripts/install-workspace.sh --target TARGET [options]

Usage (via curl — no clone needed):
  curl -fsSL https://raw.githubusercontent.com/cj-wang-sowork/openclaw-workspace-sowork/main/scripts/install-workspace.sh \
    | sh -s -- --target TARGET [options]

Targets:
  openclaw  Install the workspace files into ~/.openclaw/workspace (default)
  claude    Install an AGENTS.md launcher plus .sowork-workspace/ into a
            Claude Code project root (requires --dest)
  hermes    Install a Hermes skill pack into
            ~/.hermes/skills/openclaw-imports/openclaw-workspace-sowork (default)
  all       Install claude + openclaw + hermes (requires --dest for Claude)

Options:
  --target TARGET   One of: openclaw, claude, hermes, all
  --dest PATH       Destination path (required for claude, optional otherwise)
  --ref REF         Git branch, tag, or SHA to fetch in remote/curl mode
                    (default: main; ignored when running from a local clone)
  --force           Overwrite existing files instead of creating timestamped backups
  -h, --help        Show this help message
EOF
}

log()  { printf '%s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

normalize_path() {
  python3 - "$1" <<'PY'
import os, sys
print(os.path.realpath(os.path.expanduser(sys.argv[1])))
PY
}

ensure_safe_destination() {
  candidate=$(normalize_path "$1")
  source_root=$(normalize_path "$REPO_ROOT")

  case "$candidate" in
    "$source_root"|"$source_root"/*)
      fail "Destination $candidate overlaps the source repository $source_root. Choose a different --dest."
      ;;
  esac
}

backup_or_remove() {
  path=$1
  if [ ! -e "$path" ]; then
    return 0
  fi

  if [ "$FORCE" -eq 1 ]; then
    rm -rf "$path"
    return 0
  fi

  stamp=$(date +%Y%m%d-%H%M%S)
  mv "$path" "$path.bak.$stamp"
  log "Backed up existing $(basename "$path") -> $path.bak.$stamp"
}

copy_item() {
  src=$1
  dest_dir=$2
  [ -e "$src" ] || return 0
  base=$(basename "$src")
  mkdir -p "$dest_dir"
  backup_or_remove "$dest_dir/$base"
  cp -R "$src" "$dest_dir/$base"
}

copy_workspace_bundle() {
  bundle_dest=$1
  mkdir -p "$bundle_dest"

  for item in \
    AGENTS.md \
    HEARTBEAT.md \
    IDENTITY.md \
    MEMORY.md \
    README.md \
    SKILL.md \
    SOUL.md \
    TOOLS.md \
    USER.md \
    CONTRIBUTING.md \
    LICENSE \
    docs \
    examples \
    memory \
    outputs \
    scripts \
    skills
  do
    copy_item "$REPO_ROOT/$item" "$bundle_dest"
  done
}

write_claude_launcher() {
  launcher_root=$1
  launcher_path="$launcher_root/AGENTS.md"
  backup_or_remove "$launcher_path"
  cat > "$launcher_path" <<'EOF'
# AGENTS.md — Claude Code bootstrap for openclaw-workspace-sowork

At the start of each session, load and follow these workspace files:

- `./.sowork-workspace/AGENTS.md`
- `./.sowork-workspace/SOUL.md`
- `./.sowork-workspace/TOOLS.md`
- `./.sowork-workspace/USER.md`
- `./.sowork-workspace/IDENTITY.md`
- `./.sowork-workspace/HEARTBEAT.md`
- `./.sowork-workspace/MEMORY.md` for direct owner sessions only

Use the reusable skill prompts from `./.sowork-workspace/skills/` when the task matches.
Treat `./.sowork-workspace/` as agent context, not application source code, unless the user explicitly asks you to edit it.
EOF
}

# ── install targets ───────────────────────────────────────────────────────────
install_openclaw() {
  openclaw_dest=${1:-"$HOME/.openclaw/workspace"}
  ensure_safe_destination "$openclaw_dest"
  log "Installing OpenClaw workspace -> $openclaw_dest"
  copy_workspace_bundle "$openclaw_dest"
  log "OpenClaw install complete."
}

install_claude() {
  project_root=$1
  [ -n "$project_root" ] || fail "Claude target requires --dest /path/to/project"
  ensure_safe_destination "$project_root"
  mkdir -p "$project_root"

  if [ -e "$project_root/AGENTS.md" ] && [ "$FORCE" -ne 1 ]; then
    fail "Refusing to overwrite $project_root/AGENTS.md. Move it, merge it manually, or rerun with --force."
  fi

  claude_workspace="$project_root/.sowork-workspace"
  log "Installing Claude Code workspace context -> $claude_workspace"
  copy_workspace_bundle "$claude_workspace"
  write_claude_launcher "$project_root"
  log "Claude install complete. Claude Code will pick up AGENTS.md and load ./.sowork-workspace/."
}

install_hermes() {
  hermes_dest=${1:-"$HOME/.hermes/skills/openclaw-imports/openclaw-workspace-sowork"}
  ensure_safe_destination "$hermes_dest"
  log "Installing Hermes skill pack -> $hermes_dest"
  mkdir -p "$hermes_dest"

  backup_or_remove "$hermes_dest/SKILL.md"
  mkdir -p "$hermes_dest/templates/workspace" "$hermes_dest/references" "$hermes_dest/assets"
  cp "$REPO_ROOT/SKILL.md" "$hermes_dest/SKILL.md"

  for item in AGENTS.md HEARTBEAT.md IDENTITY.md MEMORY.md SOUL.md TOOLS.md USER.md; do
    backup_or_remove "$hermes_dest/templates/workspace/$item"
    cp "$REPO_ROOT/$item" "$hermes_dest/templates/workspace/$item"
  done

  backup_or_remove "$hermes_dest/references/README.md"
  cp "$REPO_ROOT/README.md" "$hermes_dest/references/README.md"

  backup_or_remove "$hermes_dest/references/workspace-deep-dive.md"
  cp "$REPO_ROOT/docs/workspace-deep-dive.md" "$hermes_dest/references/workspace-deep-dive.md"

  backup_or_remove "$hermes_dest/assets/skills"
  cp -R "$REPO_ROOT/skills" "$hermes_dest/assets/skills"

  log "Hermes install complete. Load the skill: openclaw-workspace-sowork"
}

# ── repo source detection ─────────────────────────────────────────────────────
# Returns 0 and sets REPO_ROOT if the script is running inside a local clone.
# Returns 1 if $0 doesn't resolve to a path within a repo (e.g. curl pipe).
_try_local_repo() {
  _tlr_sd=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || return 1
  [ -n "$_tlr_sd" ] || return 1
  _tlr_rr=$(CDPATH= cd -- "$_tlr_sd/.." 2>/dev/null && pwd) || return 1
  [ -f "$_tlr_rr/AGENTS.md" ] || return 1
  [ -f "$_tlr_rr/scripts/install-workspace.sh" ] || return 1
  REPO_ROOT=$_tlr_rr
  return 0
}

# Download a URL to a file; prefers curl, falls back to wget.
_http_get() {
  url=$1
  dest=$2
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$dest"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$dest" "$url"
  else
    fail "Neither curl nor wget found. Install one and retry."
  fi
}

# Download the repo tarball from GitHub, extract to a temp dir, set REPO_ROOT.
_fetch_remote_repo() {
  log "Remote mode: fetching $GITHUB_OWNER/$GITHUB_REPO @ $GITHUB_REF ..."
  command -v tar >/dev/null 2>&1 || fail "tar is required in remote mode but was not found."

  _TMPDIR=$(mktemp -d)
  tarball="$_TMPDIR/repo.tar.gz"
  url="https://github.com/$GITHUB_OWNER/$GITHUB_REPO/archive/$GITHUB_REF.tar.gz"

  _http_get "$url" "$tarball"

  tar -xzf "$tarball" -C "$_TMPDIR"

  # GitHub tarballs extract to a single subdirectory; find it with a glob.
  REPO_ROOT=""
  for _d in "$_TMPDIR"/*/; do
    REPO_ROOT=$_d
    break
  done
  # Strip trailing slash so all "$REPO_ROOT/..." paths are consistent.
  REPO_ROOT=${REPO_ROOT%/}

  [ -n "$REPO_ROOT" ] && [ -f "$REPO_ROOT/AGENTS.md" ] \
    || fail "Unexpected tarball layout — could not find AGENTS.md in the extracted archive."

  log "Fetched repository to $REPO_ROOT"
}

# ── argument parsing ──────────────────────────────────────────────────────────
while [ $# -gt 0 ]; do
  case "$1" in
    --target)
      [ $# -ge 2 ] || fail "--target requires a value"
      TARGET=$2; shift 2
      ;;
    --dest)
      [ $# -ge 2 ] || fail "--dest requires a value"
      DEST=$2; shift 2
      ;;
    --ref)
      [ $# -ge 2 ] || fail "--ref requires a value"
      GITHUB_REF=$2; shift 2
      ;;
    --force)
      FORCE=1; shift
      ;;
    -h|--help)
      usage; exit 0
      ;;
    *)
      fail "Unknown argument: $1"
      ;;
  esac
done

[ -n "$TARGET" ] || { usage; fail "--target is required"; }

command -v python3 >/dev/null 2>&1 || fail "python3 is required for path normalization"

# ── initialise REPO_ROOT ──────────────────────────────────────────────────────
if ! _try_local_repo 2>/dev/null; then
  _fetch_remote_repo
fi

# ── dispatch ──────────────────────────────────────────────────────────────────
case "$TARGET" in
  openclaw)
    install_openclaw "$DEST"
    ;;
  claude)
    install_claude "$DEST"
    ;;
  hermes)
    install_hermes "$DEST"
    ;;
  all)
    [ -n "$DEST" ] || fail "--target all requires --dest for the Claude project"
    install_openclaw
    install_claude "$DEST"
    install_hermes
    ;;
  *)
    fail "Unsupported target: $TARGET"
    ;;
esac
