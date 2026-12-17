#!/usr/bin/env bash
set -euo pipefail

# Dual-mode entrypoint for ghcr.io/klaracase/paperless-beleg-ocr:
#   1. `install [TARGET_DIR]` (default: /scripts):
#      Atomically copies post_consume.sh (0755) and paperless_beleg_ocr/ (0644/0755)
#      into TARGET_DIR so Paperless-ngx webserver can mount and execute them with zero git clone.
#   2. Any other arguments (default: --help, --version, --backfill ...):
#      Runs `python3 -m paperless_beleg_ocr "$@"` (dropping to non-root user `belegocr` when root).

SCRIPT_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -n "${BELEG_OCR_SRC_DIR:-}" ] && [ -d "${BELEG_OCR_SRC_DIR}" ]; then
  SRC_DIR="${BELEG_OCR_SRC_DIR}"
elif [ -d "/opt/paperless-beleg-ocr/paperless_beleg_ocr" ]; then
  SRC_DIR="/opt/paperless-beleg-ocr"
else
  SRC_DIR="${SCRIPT_SELF_DIR}"
fi

STAGE_DIR=""
cleanup_stage() {
  if [ -n "${STAGE_DIR}" ] && [ -d "${STAGE_DIR}" ]; then
    rm -rf "${STAGE_DIR}"
  fi
}

read_version() {
  python3 -c 'import pathlib, re, sys; m = re.search(r"__version__\s*=\s*\"([^\"]+)\"", pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")); print(m.group(1) if m else "unknown")' \
    "${SRC_DIR}/paperless_beleg_ocr/__init__.py"
}

run_install() {
  local target_dir="${1:-/scripts}"
  local src_hook="${SRC_DIR}/post_consume.sh"
  local src_pkg="${SRC_DIR}/paperless_beleg_ocr"

  if [ ! -f "${src_hook}" ] || [ ! -d "${src_pkg}" ]; then
    echo "[paperless-beleg-ocr] Error: source files not found in ${SRC_DIR}" >&2
    exit 1
  fi

  mkdir -p "${target_dir}"

  local target_owner=""
  if [ "$(id -u)" -eq 0 ] && command -v stat >/dev/null 2>&1; then
    target_owner="$(stat -c '%u:%g' "${target_dir}" 2>/dev/null || true)"
  fi

  STAGE_DIR="$(mktemp -d "${target_dir}/.beleg-ocr-stage.XXXXXX")"
  trap cleanup_stage EXIT

  mkdir -p "${STAGE_DIR}/paperless_beleg_ocr"
  cp "${src_hook}" "${STAGE_DIR}/post_consume.sh"

  # Copy only Python source modules (never stray __pycache__ or .pyc files).
  local py_count=0
  local py_file
  for py_file in "${src_pkg}"/*.py; do
    [ -f "${py_file}" ] || continue
    cp "${py_file}" "${STAGE_DIR}/paperless_beleg_ocr/"
    py_count=$((py_count + 1))
  done

  if [ "${py_count}" -eq 0 ]; then
    echo "[paperless-beleg-ocr] Error: no Python modules found in ${src_pkg}" >&2
    exit 1
  fi

  chmod 0755 "${STAGE_DIR}/post_consume.sh"
  chmod 0755 "${STAGE_DIR}/paperless_beleg_ocr"
  find "${STAGE_DIR}/paperless_beleg_ocr" -type f -exec chmod 0644 {} +

  # Preserve host bind-mount ownership if TARGET_DIR belongs to a non-root UID:GID
  # while keeping world-readable/executable 0644/0755 modes for Paperless webserver.
  if [ -n "${target_owner}" ] && [ "${target_owner}" != "0:0" ]; then
    chown -R "${target_owner}" "${STAGE_DIR}/post_consume.sh" "${STAGE_DIR}/paperless_beleg_ocr"
  fi

  # Atomic swap on the same filesystem so concurrent readers never observe partial state.
  mv -f "${STAGE_DIR}/post_consume.sh" "${target_dir}/post_consume.sh"
  if [ -e "${target_dir}/paperless_beleg_ocr" ]; then
    local old_dir="${target_dir}/.paperless_beleg_ocr.old.$$"
    rm -rf "${old_dir}"
    mv "${target_dir}/paperless_beleg_ocr" "${old_dir}"
    mv "${STAGE_DIR}/paperless_beleg_ocr" "${target_dir}/paperless_beleg_ocr"
    rm -rf "${old_dir}"
  else
    mv "${STAGE_DIR}/paperless_beleg_ocr" "${target_dir}/paperless_beleg_ocr"
  fi

  chmod a+rx "${target_dir}" 2>/dev/null || true

  local version
  version="$(read_version)"
  echo "paperless-beleg-ocr v${version} installed into ${target_dir}"
  echo "  - ${target_dir}/post_consume.sh (0755)"
  echo "  - ${target_dir}/paperless_beleg_ocr/ (${py_count} Python modules, 0644)"
}

if [ "${1:-}" = "install" ]; then
  shift
  if [ "$#" -gt 1 ]; then
    echo "Usage: install [TARGET_DIR]" >&2
    exit 2
  fi
  run_install "${1:-/scripts}"
  exit 0
fi

# Ensure package is importable when invoked directly from a source checkout as well as in Docker.
if [ -d "${SRC_DIR}/paperless_beleg_ocr" ]; then
  export PYTHONPATH="${SRC_DIR}${PYTHONPATH:+:${PYTHONPATH}}"
fi

# CLI mode: drop to unprivileged belegocr user when running as root inside the container.
if [ "$(id -u)" -eq 0 ] && command -v setpriv >/dev/null 2>&1 && id -u belegocr >/dev/null 2>&1; then
  uid="$(id -u belegocr)"
  gid="$(id -g belegocr)"
  exec setpriv --reuid="${uid}" --regid="${gid}" --clear-groups python3 -m paperless_beleg_ocr "$@"
fi

exec python3 -m paperless_beleg_ocr "$@"
