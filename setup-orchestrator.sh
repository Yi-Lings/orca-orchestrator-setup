#!/usr/bin/env bash
set -euo pipefail

PRESET="xhigh"
PLANNER=""
EXECUTOR=""
DEFAULT_MODEL="keep"
CLI_ONLY=0
ORCA_ONLY=0
DRY_RUN=0
RESET=0
NO_BACKUP=0
SKIP_VERIFY=0
CLI_SETTINGS=""
ORCA_SESSIONS=""

usage() {
  cat <<'EOF'
Usage: setup-orchestrator.sh [options]

Configure Google Antigravity Orchestrator planner and executor models for
standalone agy CLI and Orca agy-sessions (requires python3).

Options:
  --preset <name>          xhigh | high | medium | low | carbon | custom (default: xhigh)
  --planner <slug>         Override planner model slug
  --executor <slug>        Override executor model slug
  --default-model <mode>   keep | orchestrator-neon | orchestrator-carbon | clear (default: keep)
  --cli-only               Only update agy CLI settings.json
  --orca-only              Only update Orca agy-sessions settings.json files
  --dry-run                Preview changes without modifying files
  --reset                  Remove the 'orchestrator' block from target files
  --no-backup              Do not create .bak.<timestamp> backup files
  --skip-verify            Skip running agy startup verification check
  --cli-settings <path>    Override CLI settings.json path
  --orca-sessions <path>   Override Orca agy-sessions directory path
  -h, --help               Show this help message

Examples:
  ./setup-orchestrator.sh
  ./setup-orchestrator.sh --preset high --dry-run
  ./setup-orchestrator.sh --planner gemini-4-neon-xhigh --executor gemini-4-hydrogen-xhigh
  ./setup-orchestrator.sh --reset --default-model clear
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --preset)
      [[ $# -ge 2 ]] || { echo "[ERROR] --preset requires a value." >&2; exit 1; }
      PRESET="$2"
      shift 2
      ;;
    --planner)
      [[ $# -ge 2 ]] || { echo "[ERROR] --planner requires a value." >&2; exit 1; }
      PLANNER="$2"
      shift 2
      ;;
    --executor)
      [[ $# -ge 2 ]] || { echo "[ERROR] --executor requires a value." >&2; exit 1; }
      EXECUTOR="$2"
      shift 2
      ;;
    --default-model)
      [[ $# -ge 2 ]] || { echo "[ERROR] --default-model requires a value." >&2; exit 1; }
      DEFAULT_MODEL="$2"
      shift 2
      ;;
    --cli-only)
      CLI_ONLY=1
      shift
      ;;
    --orca-only)
      ORCA_ONLY=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --reset)
      RESET=1
      shift
      ;;
    --no-backup)
      NO_BACKUP=1
      shift
      ;;
    --skip-verify)
      SKIP_VERIFY=1
      shift
      ;;
    --cli-settings)
      [[ $# -ge 2 ]] || { echo "[ERROR] --cli-settings requires a value." >&2; exit 1; }
      CLI_SETTINGS="$2"
      shift 2
      ;;
    --orca-sessions)
      [[ $# -ge 2 ]] || { echo "[ERROR] --orca-sessions requires a value." >&2; exit 1; }
      ORCA_SESSIONS="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$CLI_ONLY" -eq 1 && "$ORCA_ONLY" -eq 1 ]]; then
  echo "[ERROR] --cli-only and --orca-only cannot be used together." >&2
  exit 1
fi

case "$PRESET" in
  xhigh|high|medium|low|carbon|custom) ;;
  *)
    echo "[ERROR] Invalid --preset: $PRESET" >&2
    exit 1
    ;;
esac

case "$DEFAULT_MODEL" in
  keep|orchestrator-neon|orchestrator-carbon|clear) ;;
  *)
    echo "[ERROR] Invalid --default-model: $DEFAULT_MODEL" >&2
    exit 1
    ;;
esac

if ! command -v python3 >/dev/null 2>&1; then
  echo "[ERROR] python3 is required to safely update settings.json." >&2
  exit 1
fi

if [[ -z "$CLI_SETTINGS" ]]; then
  CLI_SETTINGS="$HOME/.gemini/antigravity-cli/settings.json"
fi

if [[ -z "$ORCA_SESSIONS" ]]; then
  OS_NAME="$(uname -s 2>/dev/null || echo unknown)"
  case "$OS_NAME" in
    Darwin)
      ORCA_SESSIONS="$HOME/Library/Application Support/orca/agy-sessions"
      ;;
    Linux)
      ORCA_SESSIONS="${XDG_CONFIG_HOME:-$HOME/.config}/orca/agy-sessions"
      ;;
    MINGW*|MSYS*|CYGWIN*)
      if [[ -n "${APPDATA:-}" ]]; then
        if command -v cygpath >/dev/null 2>&1; then
          ORCA_SESSIONS="$(cygpath -u "$APPDATA")/orca/agy-sessions"
        else
          ORCA_SESSIONS="$APPDATA/orca/agy-sessions"
        fi
      fi
      ;;
    *)
      ORCA_SESSIONS="${XDG_CONFIG_HOME:-$HOME/.config}/orca/agy-sessions"
      ;;
  esac
fi

export CFG_PRESET="$PRESET"
export CFG_PLANNER="$PLANNER"
export CFG_EXECUTOR="$EXECUTOR"
export CFG_DEFAULT_MODEL="$DEFAULT_MODEL"
export CFG_CLI_ONLY="$CLI_ONLY"
export CFG_ORCA_ONLY="$ORCA_ONLY"
export CFG_DRY_RUN="$DRY_RUN"
export CFG_RESET="$RESET"
export CFG_NO_BACKUP="$NO_BACKUP"
export CFG_CLI_SETTINGS="$CLI_SETTINGS"
export CFG_ORCA_SESSIONS="$ORCA_SESSIONS"

python3 - <<'PY'
import datetime
import json
import os
import shutil
import sys

PRESETS = {
    "xhigh": ("gemini-4-neon-xhigh", "gemini-helium-xhigh"),
    "high": ("gemini-4-neon-high", "gemini-helium-high"),
    "medium": ("gemini-4-neon-medium", "gemini-helium-medium"),
    "low": ("gemini-4-neon-low", "gemini-helium-low"),
    "carbon": ("gemini-4-carbon-high", "gemini-helium-high"),
}

KNOWN_MODELS = {
    "gemini-4-neon-low",
    "gemini-4-neon-medium",
    "gemini-4-neon-high",
    "gemini-4-neon-xhigh",
    "gemini-4-carbon-low",
    "gemini-4-carbon-medium",
    "gemini-4-carbon-high",
    "gemini-helium-low",
    "gemini-helium-medium",
    "gemini-helium-high",
    "gemini-helium-xhigh",
    "gemini-4-hydrogen-low",
    "gemini-4-hydrogen-medium",
    "gemini-4-hydrogen-high",
    "gemini-4-hydrogen-xhigh",
    "claude-opus-5-5-low",
    "claude-opus-5-5-medium",
    "claude-opus-5-5-high",
    "claude-sonnet-5-5-low",
    "claude-sonnet-5-5-medium",
    "claude-sonnet-5-5-high",
}

DEFAULT_MODEL_MAP = {
    "orchestrator-neon": "gemini-pro-orchestrator-neon",
    "orchestrator-carbon": "gemini-pro-orchestrator",
}

preset = os.environ["CFG_PRESET"]
planner_arg = os.environ["CFG_PLANNER"].strip()
executor_arg = os.environ["CFG_EXECUTOR"].strip()
default_model = os.environ["CFG_DEFAULT_MODEL"]
cli_only = os.environ["CFG_CLI_ONLY"] == "1"
orca_only = os.environ["CFG_ORCA_ONLY"] == "1"
dry_run = os.environ["CFG_DRY_RUN"] == "1"
reset = os.environ["CFG_RESET"] == "1"
no_backup = os.environ["CFG_NO_BACKUP"] == "1"
cli_settings = os.environ["CFG_CLI_SETTINGS"]
orca_sessions = os.environ["CFG_ORCA_SESSIONS"]

target_planner = ""
target_executor = ""
if not reset:
    if preset == "custom":
        if not planner_arg or not executor_arg:
            print("[ERROR] --preset custom requires both --planner and --executor.", file=sys.stderr)
            sys.exit(1)
        target_planner = planner_arg
        target_executor = executor_arg
    else:
        base_planner, base_executor = PRESETS[preset]
        target_planner = planner_arg or base_planner
        target_executor = executor_arg or base_executor

    if target_planner not in KNOWN_MODELS:
        print(f"[WARN] Planner model '{target_planner}' is not in the known agy 1.6.1 list; proceeding anyway.")
    if target_executor not in KNOWN_MODELS:
        print(f"[WARN] Executor model '{target_executor}' is not in the known agy 1.6.1 list; proceeding anyway.")

targets = []
if not orca_only:
    targets.append(cli_settings)
if not cli_only:
    if not orca_sessions:
        print("[INFO] Orca agy-sessions directory could not be determined; skipping Orca sessions.")
    elif not os.path.isdir(orca_sessions):
        print(f"[INFO] Orca agy-sessions directory not found, skipping: {orca_sessions}")
    else:
        subdirs = sorted(
            entry for entry in os.listdir(orca_sessions)
            if os.path.isdir(os.path.join(orca_sessions, entry))
        )
        if not subdirs:
            print(f"[INFO] No session subdirectories found under: {orca_sessions}")
        for name in subdirs:
            targets.append(os.path.join(orca_sessions, name, "settings.json"))

if not targets:
    print("[INFO] No target settings.json files selected.")
    sys.exit(0)

timestamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")

print("=== Antigravity Orchestrator Setup ===")
if reset:
    print("Mode         : RESET (remove 'orchestrator' block)")
else:
    print(f"Mode         : APPLY (preset={preset})")
    print(f"Planner      : {target_planner}")
    print(f"Executor     : {target_executor}")
print(f"DefaultModel : {default_model}")
print(f"DryRun       : {dry_run}")
print(f"Targets      : {len(targets)}")
print()

updated = 0
skipped = 0
errors = 0

for path in targets:
    exists = os.path.isfile(path)
    if exists:
        try:
            with open(path, "r", encoding="utf-8-sig") as f:
                raw = f.read()
            data = {} if not raw.strip() else json.loads(raw)
        except Exception as exc:
            print(f"[ERROR] Failed to parse existing JSON (file left untouched): {path}", file=sys.stderr)
            print(f"        {exc}", file=sys.stderr)
            errors += 1
            continue
        if not isinstance(data, dict):
            print(f"[ERROR] Root JSON value is not an object (file left untouched): {path}", file=sys.stderr)
            errors += 1
            continue
    else:
        if reset:
            print(f"[SKIP] File does not exist: {path}")
            skipped += 1
            continue
        data = {}

    changed = False
    if reset:
        if "orchestrator" in data:
            del data["orchestrator"]
            changed = True
    else:
        data["orchestrator"] = {
            "planner": target_planner,
            "executor": target_executor,
        }
        changed = True

    if default_model == "clear":
        if "model" in data:
            del data["model"]
            changed = True
    elif default_model != "keep":
        data["model"] = DEFAULT_MODEL_MAP[default_model]
        changed = True

    if not changed:
        print(f"[SKIP] No changes needed: {path}")
        skipped += 1
        continue

    serialized = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    json.loads(serialized)

    if dry_run:
        verb = "update" if exists else "create"
        print(f"[DRY-RUN] Would {verb} : {path}")
        updated += 1
        continue

    parent = os.path.dirname(path)
    if parent and not os.path.isdir(parent):
        os.makedirs(parent, exist_ok=True)

    if exists and not no_backup:
        backup_path = f"{path}.bak.{timestamp}"
        shutil.copy2(path, backup_path)
        print(f"[BACKUP] {backup_path}")

    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(serialized)
    print(f"[OK] Updated: {path}")
    updated += 1

print()
print(f"Summary: updated={updated}, skipped={skipped}, errors={errors}")
if errors > 0:
    sys.exit(1)
PY

if [[ "$DRY_RUN" -eq 0 && "$SKIP_VERIFY" -eq 0 ]]; then
  if command -v agy >/dev/null 2>&1; then
    echo
    echo "[VERIFY] Running agy startup check..."
    if agy -p '/effort' --model gemini-pro-orchestrator-neon --output-format json >/dev/null 2>&1; then
      echo "[VERIFY] agy accepted settings.json (exit 0)."
    else
      echo "[WARN] agy check returned non-zero status; inspect your settings manually if needed."
    fi
  else
    echo
    echo "[INFO] agy CLI not found in PATH; skipping runtime verification."
  fi
fi

echo
echo "Notes:"
echo "  - Standalone agy CLI reads settings.json orchestrator planner/executor directly."
echo "  - Antigravity Desktop App stores its own values via Settings -> Models -> Orchestrator Settings."
echo "  - On agy 1.6.1 / Orca 1.4.314, Orca Chat (agy acp) uses fixed Orchestrator preset slots and ignores xhigh overrides; select standalone Gemini Neon / Helium + Extra or run agy in a terminal when true Extra High is required."
