#!/usr/bin/env bash
# Run locally on the owner's device. Never run inside Actions.
set -euo pipefail
umask 077
repo=FrezzDEV/FlowLy-v3
dir="$HOME/.flowly-signing"
key="$dir/flowly.p12"
[[ -z "${CI:-}" && -t 0 ]] || exit 1
for tool in gh keytool base64; do
  command -v "$tool" >/dev/null || { echo "Missing $tool"; exit 1; }
done
gh auth status --hostname github.com
existing=$(gh secret list --repo "$repo" --json name --jq '.[].name')
if grep -Eq '^(KEYSTORE_BASE64|KEY_ALIAS|KEY_PASSWORD)$' <<< "$existing"; then
  echo 'Signing secrets already exist. Stopping to avoid replacing the key.'
  exit 1
fi
mkdir -p "$dir"
if [[ ! -e "$key" ]]; then
  if grep -qx KEYSTORE_PASSWORD <<< "$existing"; then
    echo 'Partial signing configuration found. Restore the original key before continuing.'
    exit 1
  fi
  echo 'Придумай длинный пароль и сохрани его в менеджере паролей.'
  keytool -genkeypair -keystore "$key" -storetype PKCS12 -alias flowly \
    -keyalg RSA -keysize 3072 -validity 12000 -dname 'CN=FlowLy'
fi
echo "Резервная копия обязательна. Сохрани $key и пароль в безопасном месте."
read -rsp 'Введи пароль ключа ещё раз для GitHub Actions: ' pass
echo
[[ -n "$pass" ]] || exit 1
export FLOWLY_LOCAL_PASS="$pass"
keytool -list -v -keystore "$key" -alias flowly -storepass:env FLOWLY_LOCAL_PASS
unset FLOWLY_LOCAL_PASS
read -rp "Записать ключ и пароль в Actions Secrets $repo? [yes] " confirm
[[ "$confirm" == yes ]] || exit 1
printf '%s' "$pass" | gh secret set KEYSTORE_PASSWORD --repo "$repo"
unset pass
base64 < "$key" | tr -d '\n' | gh secret set KEYSTORE_BASE64 --repo "$repo"
echo 'Готово. Запусти Android → Run workflow в GitHub Actions.'
