#!/usr/bin/env bash
#
# setup-user.sh — generic installer.
#
# Like scripts/<user>.sh, but the username is supplied at runtime instead of
# being baked in, so you only need a public key under keys/<user>.pub — no
# per-user script required.
#
# Usage:
#   curl -fsSL .../setup-user.sh | sudo USERNAME=alice bash
#
# It is idempotent: re-running will not duplicate the user, the sudoers
# entry, or the authorized key.

set -euo pipefail

# --- configuration ---------------------------------------------------------

USERNAME="${USERNAME:-}"
KEY_BASE_URL="${KEY_BASE_URL:-https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/keys}"
GRANT_SUDO="${GRANT_SUDO:-true}"

# --- helpers ---------------------------------------------------------------

log()  { echo "[create-ssh-user-key] $*"; }
fail() { echo "[create-ssh-user-key] ERROR: $*" >&2; exit 1; }

require_root() {
  [[ "$(id -u)" -eq 0 ]] || fail "this script must be run as root (try: sudo bash)."
}

validate_username() {
  [[ -n "${USERNAME}" ]] || fail "USERNAME is not set. Run with: sudo USERNAME=<name> bash"
  [[ "${USERNAME}" =~ ^[a-z_][a-z0-9_-]*$ ]] || fail "invalid USERNAME '${USERNAME}'."
}

create_user() {
  if id "${USERNAME}" &>/dev/null; then
    log "user '${USERNAME}' already exists - skipping creation."
  else
    log "creating user '${USERNAME}' ..."
    useradd --create-home --shell /bin/bash "${USERNAME}"
  fi
}

configure_sudo() {
  if [[ "${GRANT_SUDO}" != "true" ]]; then
    log "GRANT_SUDO is '${GRANT_SUDO}' - skipping sudo configuration."
    return
  fi

  local sudoers_file="/etc/sudoers.d/90-${USERNAME}"
  log "granting passwordless sudo via ${sudoers_file} ..."
  # Create the file with restrictive permissions atomically so it is never
  # momentarily world-readable between creation and chmod.
  ( umask 0337 && printf '%s ALL=(ALL) NOPASSWD:ALL\n' "${USERNAME}" > "${sudoers_file}" )
  chmod 0440 "${sudoers_file}"

  if ! visudo -cf "${sudoers_file}" >/dev/null; then
    rm -f "${sudoers_file}"
    fail "generated sudoers file failed validation; removed it."
  fi
}

install_key() {
  local key_url home_dir ssh_dir auth_keys tmp_key
  key_url="${KEY_BASE_URL}/${USERNAME}.pub"
  home_dir="$(getent passwd "${USERNAME}" | cut -d: -f6)"
  [[ -n "${home_dir}" ]] || fail "could not determine home directory for '${USERNAME}'."
  ssh_dir="${home_dir}/.ssh"
  auth_keys="${ssh_dir}/authorized_keys"

  install -d -m 0700 -o "${USERNAME}" -g "${USERNAME}" "${ssh_dir}"

  tmp_key="$(mktemp)"
  trap 'rm -f "${tmp_key}"' RETURN

  log "fetching public key from ${key_url} ..."
  curl -fsSL "${key_url}" -o "${tmp_key}" \
    || fail "failed to download public key from ${key_url}."

  grep -Eq '^(ssh-(rsa|ed25519|dss)|ecdsa-sha2-)' "${tmp_key}" \
    || fail "downloaded file does not look like an SSH public key."

  touch "${auth_keys}"
  if grep -qxFf "${tmp_key}" "${auth_keys}"; then
    log "key already present in authorized_keys - skipping."
  else
    cat "${tmp_key}" >> "${auth_keys}"
    log "key added to ${auth_keys}."
  fi

  chown -R "${USERNAME}:${USERNAME}" "${ssh_dir}"
  chmod 0700 "${ssh_dir}"
  chmod 0600 "${auth_keys}"
}

main() {
  require_root
  validate_username
  create_user
  configure_sudo
  install_key
  log "done: user '${USERNAME}' is ready."
}

main "$@"
