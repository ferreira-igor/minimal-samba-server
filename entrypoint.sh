#!/bin/bash
set -euo pipefail

echo ">> Initializing Samba container..."

if [[ -z "${USER_NAME_0:-}" || ( -z "${USER_PASS_0:-}" && -z "${USER_PASS_0_FILE:-}" ) ]]; then
  echo "ERROR: USER_NAME_0 and USER_PASS_0 (or USER_PASS_0_FILE) are mandatory."
  exit 1
fi

if [[ -z "${SHARE_WORKGROUP:-}" ]]; then
  echo "ERROR: SHARE_WORKGROUP is mandatory."
  exit 1
fi

if [[ ! "${SHARE_WORKGROUP}" =~ ^[A-Za-z0-9_-]{1,15}$ ]]; then
  echo "ERROR: SHARE_WORKGROUP must be 1-15 characters: letters, digits, '-' or '_'."
  exit 1
fi

# Always render from the pristine template so restarts are idempotent
cp /etc/samba/smb.conf.template /etc/samba/smb.conf

HOSTNAME_VALUE=$(hostname | tr '[:lower:]' '[:upper:]' | cut -c1-15)
sed -i "s/WORKGROUP_REPLACE/${SHARE_WORKGROUP}/g; s/HOSTNAME_REPLACE/${HOSTNAME_VALUE}/g" /etc/samba/smb.conf

create_user () {
  local IDX="$1"

  local USER_VAR="USER_NAME_${IDX}"
  local PASS_VAR="USER_PASS_${IDX}"

  local FILE_VAR="USER_PASS_${IDX}_FILE"

  local USERNAME="${!USER_VAR:-}"
  local PASSWORD="${!PASS_VAR:-}"

  if [[ -z "$PASSWORD" && -n "${!FILE_VAR:-}" ]]; then
    PASSWORD="$(< "${!FILE_VAR}")"
  fi

  if [[ -z "$USERNAME" || -z "$PASSWORD" ]]; then
    return
  fi

  if [[ ! "$USERNAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
    echo "ERROR: invalid user name '${USERNAME}' (USER_NAME_${IDX})."
    exit 1
  fi

  local USER_UID=$((1000 + 10#${IDX}))
  local USER_GID=$((1000 + IDX))

  echo ">> Creating user ${USERNAME} (UID=${USER_UID}, GID=${USER_GID})"

  if ! getent group "${USERNAME}" >/dev/null; then
    groupadd -g "${USER_GID}" "${USERNAME}"
  fi

  if ! id "${USERNAME}" >/dev/null 2>&1; then
    useradd \
      -u "${USER_UID}" \
      -g "${USER_GID}" \
      -M \
      -s /bin/bash \
      "${USERNAME}"
  fi

  HOME_DIR="/home/${USERNAME}"

  mkdir -p "${HOME_DIR}"

  setfacl -Rb "${HOME_DIR}" 2>/dev/null || true

  if [[ -n "$(find "${HOME_DIR}" ! -user "${USERNAME}" -print -quit)" ]]; then
    chown -R "${USERNAME}:${USERNAME}" "${HOME_DIR}"
  fi

  find "${HOME_DIR}" -type d ! -perm 700 -exec chmod 700 {} \;
  find "${HOME_DIR}" -type f ! -perm 600 -exec chmod 600 {} \;

  printf '%s\n%s\n' "$PASSWORD" "$PASSWORD" | smbpasswd -a -s "$USERNAME"
  smbpasswd -e "${USERNAME}"
}

while IFS= read -r USER_VAR; do
  IDX="${USER_VAR#USER_NAME_}"
  [[ "$IDX" =~ ^[0-9]+$ ]] || continue
  create_user "$IDX"
done < <(compgen -A variable USER_NAME_ | sort -V)

testparm -s >/dev/null

echo ">> Starting Samba..."
exec smbd --foreground --no-process-group --debug-stdout