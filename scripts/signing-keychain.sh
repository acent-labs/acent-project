run_signing_keychain_command() {
  local LC_ALL=C command_name="$1" command_line="" argument
  for argument in "$@"; do
    if [[ "$argument" == *$'\n'* ]]; then
      echo "Keychain command arguments cannot contain newlines." >&2
      return 1
    fi
    argument="${argument//\\/\\\\}"
    argument="${argument//\"/\\\"}"
    command_line+="\"$argument\" "
  done
  if (( ${#command_line} > 4094 )); then
    echo "Keychain command is too long for security's interactive input." >&2
    return 1
  fi
  if ! printf '%s\n' "$command_line" | /usr/bin/security -i -q >/dev/null 2>&1; then
    printf 'Keychain command failed: %s\n' "$command_name" >&2
    return 1
  fi
}
