#!/usr/bin/env bash
set -euo pipefail

# Idempotent setup helper for adding klaracase/beleg-ocr-0.8b (zero-clone GHCR)
# to an existing Paperless-ngx Docker Compose directory.

DEFAULT_REF="v0.1.0"
REPO_SLUG="klaracase/paperless-beleg-ocr"
TARGET_DIR="."
REF="${BELEG_OCR_REF:-${DEFAULT_REF}}"
NON_INTERACTIVE="false"

usage() {
  cat <<'EOF'
Usage: setup.sh [OPTIONS]

Configure zero-clone GHCR offline German accounting OCR for an existing
Paperless-ngx Docker Compose stack without clobbering existing files or .env keys.

Options:
  --dir PATH           Path to your Paperless-ngx Docker Compose directory (default: .)
  --ref REF            Git tag or branch to fetch docker-compose.override.yml from (default: v0.1.0)
  --non-interactive    Do not prompt for PAPERLESS_TOKEN on stdin
  -h, --help           Show this help message and exit
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dir)
      [ "$#" -ge 2 ] || { echo "[setup] Error: --dir requires a path" >&2; exit 2; }
      TARGET_DIR="$2"
      shift 2
      ;;
    --ref)
      [ "$#" -ge 2 ] || { echo "[setup] Error: --ref requires a value" >&2; exit 2; }
      REF="$2"
      shift 2
      ;;
    --non-interactive)
      NON_INTERACTIVE="true"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[setup] Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ ! -d "${TARGET_DIR}" ]; then
  echo "[setup] Error: directory does not exist: ${TARGET_DIR}" >&2
  exit 1
fi

TARGET_DIR="$(cd "${TARGET_DIR}" && pwd)"

# 1. Locate existing Paperless-ngx Compose file
BASE_COMPOSE=""
for candidate in docker-compose.yml docker-compose.yaml compose.yml compose.yaml; do
  if [ -f "${TARGET_DIR}/${candidate}" ]; then
    BASE_COMPOSE="${candidate}"
    break
  fi
done

if [ -z "${BASE_COMPOSE}" ]; then
  echo "[setup] Error: no docker-compose.yml or compose.yml found in ${TARGET_DIR}." >&2
  echo "[setup] Run this script inside your Paperless-ngx Docker Compose directory (or pass --dir PATH)." >&2
  echo "[setup] Want a standalone sandbox first? Download and run docker-compose.demo.yml instead." >&2
  exit 1
fi

echo "[setup] Found existing Compose file: ${TARGET_DIR}/${BASE_COMPOSE}"

# 2. Place zero-clone GHCR override without clobbering unrelated user overrides
OVERRIDE_NAME="docker-compose.override.yml"
OVERRIDE_PATH="${TARGET_DIR}/${OVERRIDE_NAME}"
USING_DEFAULT_OVERRIDE="true"

if [ -f "${OVERRIDE_PATH}" ]; then
  if grep -q "beleg-ocr-init" "${OVERRIDE_PATH}" 2>/dev/null; then
    echo "[setup] Existing ${OVERRIDE_NAME} already configures beleg-ocr-init; leaving it untouched."
  else
    OVERRIDE_NAME="docker-compose.beleg-ocr.yml"
    OVERRIDE_PATH="${TARGET_DIR}/${OVERRIDE_NAME}"
    USING_DEFAULT_OVERRIDE="false"
    echo "[setup] Existing docker-compose.override.yml belongs to another config; writing ${OVERRIDE_NAME} instead."
  fi
fi

if [ ! -f "${OVERRIDE_PATH}" ]; then
  SCRIPT_DIR=""
  if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  fi
  LOCAL_SRC="${SCRIPT_DIR}/docker-compose.override.yml"

  if [ -n "${SCRIPT_DIR}" ] && [ -f "${LOCAL_SRC}" ] && [ "${LOCAL_SRC}" != "${OVERRIDE_PATH}" ]; then
    cp "${LOCAL_SRC}" "${OVERRIDE_PATH}"
    echo "[setup] Copied ${OVERRIDE_NAME} from local checkout."
  else
    if ! command -v curl >/dev/null 2>&1; then
      echo "[setup] Error: curl is required to download ${OVERRIDE_NAME}." >&2
      exit 1
    fi
    RAW_URL="https://raw.githubusercontent.com/${REPO_SLUG}/${REF}/docker-compose.override.yml"
    echo "[setup] Downloading ${RAW_URL} -> ${OVERRIDE_PATH}"
    curl -fsSL "${RAW_URL}" -o "${OVERRIDE_PATH}"
  fi
fi

# 3. Safely ensure PAPERLESS_TOKEN in .env without clobbering existing keys
ENV_FILE="${TARGET_DIR}/.env"
has_real_token="false"
has_token_line="false"

if [ -f "${ENV_FILE}" ]; then
  if grep -Eq '^[[:space:]]*PAPERLESS_TOKEN=' "${ENV_FILE}"; then
    has_token_line="true"
    existing_val="$(grep -E '^[[:space:]]*PAPERLESS_TOKEN=' "${ENV_FILE}" | tail -n 1 | cut -d'=' -f2- | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    if [ -n "${existing_val}" ] && [ "${existing_val}" != "replace-with-your-paperless-api-token" ] && [ "${existing_val}" != "your-paperless-api-token" ]; then
      has_real_token="true"
    fi
  fi
fi

if [ "${has_real_token}" = "true" ]; then
  echo "[setup] Existing PAPERLESS_TOKEN found in ${ENV_FILE}; keeping it unchanged."
else
  new_token="${PAPERLESS_TOKEN:-}"
  if [ -z "${new_token}" ] && [ "${NON_INTERACTIVE}" != "true" ] && [ -t 0 ]; then
    echo ""
    echo "Enter your Paperless-ngx API token (Profile -> My Profile -> Auth Token in Paperless UI)."
    echo "Press Enter to skip and add PAPERLESS_TOKEN to .env manually later."
    printf "PAPERLESS_TOKEN: "
    read -r -s new_token || true
    echo ""
  fi

  if [ -n "${new_token}" ]; then
    if [ "${has_token_line}" = "true" ]; then
      tmp_env="$(mktemp "${TARGET_DIR}/.env.tmp.XXXXXX")"
      awk -v tok="${new_token}" '
        BEGIN { updated = 0 }
        /^[[:space:]]*PAPERLESS_TOKEN=/ && !updated {
          print "PAPERLESS_TOKEN=" tok
          updated = 1
          next
        }
        { print }
      ' "${ENV_FILE}" > "${tmp_env}"
      chmod --reference="${ENV_FILE}" "${tmp_env}" 2>/dev/null || chmod 0600 "${tmp_env}"
      mv "${tmp_env}" "${ENV_FILE}"
      echo "[setup] Updated PAPERLESS_TOKEN in ${ENV_FILE} (other keys preserved)."
    else
      if [ -f "${ENV_FILE}" ]; then
        # Ensure trailing newline before appending
        if [ -s "${ENV_FILE}" ] && [ "$(tail -c 1 "${ENV_FILE}" | wc -l)" -eq 0 ]; then
          printf '\n' >> "${ENV_FILE}"
        fi
        printf '\n# Added by paperless-beleg-ocr setup\nPAPERLESS_TOKEN=%s\n' "${new_token}" >> "${ENV_FILE}"
      else
        umask 077
        printf '# Added by paperless-beleg-ocr setup\nPAPERLESS_TOKEN=%s\n' "${new_token}" > "${ENV_FILE}"
      fi
      echo "[setup] Appended PAPERLESS_TOKEN to ${ENV_FILE}."
    fi
  else
    if [ "${has_token_line}" != "true" ]; then
      if [ -f "${ENV_FILE}" ] && [ -s "${ENV_FILE}" ] && [ "$(tail -c 1 "${ENV_FILE}" | wc -l)" -eq 0 ]; then
        printf '\n' >> "${ENV_FILE}"
      fi
      printf '\n# Set your Paperless-ngx API token (Profile -> My Profile -> Auth Token)\nPAPERLESS_TOKEN=replace-with-your-paperless-api-token\n' >> "${ENV_FILE}"
      echo "[setup] Added PAPERLESS_TOKEN placeholder to ${ENV_FILE}. Set it before running docker compose up -d."
    else
      echo "[setup] Remember to set PAPERLESS_TOKEN in ${ENV_FILE} before running docker compose up -d."
    fi
  fi
fi

# 4. Print exact next commands
echo ""
echo "[setup] Done. Next steps:"
if [ "${USING_DEFAULT_OVERRIDE}" = "true" ]; then
  echo "  cd \"${TARGET_DIR}\""
  echo "  docker compose up -d"
  echo "  docker compose logs -f beleg-ocr webserver"
  echo ""
  echo "Optional dry-run backfill against existing documents:"
  echo "  docker compose exec webserver env PYTHONPATH=/usr/src/paperless/scripts/beleg-ocr \\"
  echo "    python3 -m paperless_beleg_ocr --backfill --tag inbox --limit 5 --dry-run"
else
  echo "  cd \"${TARGET_DIR}\""
  echo "  docker compose -f ${BASE_COMPOSE} -f ${OVERRIDE_NAME} up -d"
  echo "  docker compose -f ${BASE_COMPOSE} -f ${OVERRIDE_NAME} logs -f beleg-ocr webserver"
  echo ""
  echo "Optional dry-run backfill against existing documents:"
  echo "  docker compose -f ${BASE_COMPOSE} -f ${OVERRIDE_NAME} exec webserver \\"
  echo "    env PYTHONPATH=/usr/src/paperless/scripts/beleg-ocr \\"
  echo "    python3 -m paperless_beleg_ocr --backfill --tag inbox --limit 5 --dry-run"
fi
