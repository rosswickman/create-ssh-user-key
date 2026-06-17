#!/usr/bin/env bash
#
# create-ssh-user-key
#
# Provision a login user on a machine and install their SSH public key.
# This script is self-contained so it can be run directly over the network:
#
#   curl -fsSL .../scripts/__USERNAME__.sh | sudo bash
#
# It is idempotent: running it again will not duplicate the user, the
# sudoers entry, or the authorized key.
#
# ---------------------------------------------------------------------------
# This file is GENERATED from script-template.sh by bin/add-user.
# Do not edit scripts/*.sh by hand; edit the template and regenerate.
# ---------------------------------------------------------------------------

set -euo pipefail

# --- configuration ---------------------------------------------------------

USERNAME="__USERNAME__"
KEY_URL="https://raw.githubusercontent.com/rosswickman/create-ssh-user-key/master/keys/__USERNAME__.pub"

# Grant passwordless sudo to the new user. Override at runtime with:
#   curl -fsSL .../__USERNAME__.sh | sudo GRANT_SUDO=false bash
GRANT_SUDO="${GRANT_SUDO:-true}"

# --- helpers ---------------------------------------------------------------

log()  { echo "[create-ssh-user-key] $*"; }
fail() { echo "[create-ssh-user-key] ERROR: $*" >&2; exit 1; }

require_root() {
  [[ "$(id -u)" -eq 0 ]] || fail "this script must be run as root (try: sudo bash)."
}

validate_username() {
  # Defense in depth: the name is substituted at generation time by
  # bin/add-user (which validates it), but re-check here so a hand-edited
  # script can never feed an unexpected value to useradd/sudoers/paths.
  [[ "${USERNAME}" =~ ^[a-z_][a-z0-9_-]*$ ]] || fail "invalid username '${USERNAME}'."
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

  # Use a dedicated file in /etc/sudoers.d rather than editing /etc/sudoers
  # directly, and validate it before leaving it in place.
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
  local home_dir ssh_dir auth_keys tmp_key
  home_dir="$(getent passwd "${USERNAME}" | cut -d: -f6)"
  [[ -n "${home_dir}" ]] || fail "could not determine home directory for '${USERNAME}'."
  ssh_dir="${home_dir}/.ssh"
  auth_keys="${ssh_dir}/authorized_keys"

  install -d -m 0700 -o "${USERNAME}" -g "${USERNAME}" "${ssh_dir}"

  tmp_key="$(mktemp)"
  trap 'rm -f "${tmp_key}"' RETURN

  log "fetching public key from ${KEY_URL} ..."
  curl -fsSL "${KEY_URL}" -o "${tmp_key}" \
    || fail "failed to download public key from ${KEY_URL}."

  # Make sure we actually downloaded a key and not an error page.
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
