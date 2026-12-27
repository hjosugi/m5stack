#!/usr/bin/env bash
set -euo pipefail
# shellcheck disable=SC2034

TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT

REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
export M5_SYSFS_ROOT="$TEST_ROOT/sys"
export M5_DEV_ROOT="$TEST_ROOT/dev"
export M5_BY_ID_ROOT="$TEST_ROOT/dev/serial/by-id"
export M5_ENV_FILE="$TEST_ROOT/.env"

mkdir -p "$M5_SYSFS_ROOT/1-1" "$M5_SYSFS_ROOT/1-1:1.0/tty/ttyACM0" "$M5_BY_ID_ROOT"
printf '303a\n' > "$M5_SYSFS_ROOT/1-1/idVendor"
printf '1001\n' > "$M5_SYSFS_ROOT/1-1/idProduct"
printf 'Espressif\n' > "$M5_SYSFS_ROOT/1-1/manufacturer"
printf 'USB JTAG/serial debug unit\n' > "$M5_SYSFS_ROOT/1-1/product"
printf 'test-serial\n' > "$M5_SYSFS_ROOT/1-1/serial"
: > "$M5_DEV_ROOT/ttyACM0"
ln -s ../../ttyACM0 "$M5_BY_ID_ROOT/usb-test-if00"

# shellcheck source=../scripts/lib/common.sh
source "$REPO_ROOT/scripts/lib/common.sh"

detect_m5_usb
[[ $DETECTED_VID == 303a ]]
[[ $DETECTED_PID == 1001 ]]
[[ $DETECTED_SERIAL == test-serial ]]
[[ $DETECTED_PORT == "$M5_BY_ID_ROOT/usb-test-if00" ]]

printf 'SHARED_SETTING=test-only\r\nM5_USB_SERIAL=\r\n' > "$M5_ENV_FILE"
"$REPO_ROOT/scripts/init-env.sh" > /dev/null
[[ $(env_get SHARED_SETTING "$M5_ENV_FILE") == test-only ]]
[[ $(env_get M5_USB_SERIAL "$M5_ENV_FILE") == test-serial ]]
if "$REPO_ROOT/scripts/init-env.sh" > /dev/null 2>&1; then
  printf '登録済みの端末を --force なしで初期化できてしまいました。\n' >&2
  exit 1
fi

M5_MODEL=M5StackChan
M5_FQBN=m5stack:esp32:m5stack_cores3
M5_PORT=$DETECTED_PORT
M5_USB_SERIAL=$DETECTED_SERIAL
M5_USB_VID=$DETECTED_VID
M5_USB_PID=$DETECTED_PID
write_local_env
[[ $(env_get SHARED_SETTING "$M5_ENV_FILE") == test-only ]]

unset M5_MODEL M5_FQBN M5_PORT M5_USB_SERIAL M5_USB_VID M5_USB_PID
load_local_env
[[ $M5_MODEL == M5StackChan ]]
[[ $M5_USB_SERIAL == test-serial ]]
[[ $(stat -c %a "$M5_ENV_FILE") == 600 ]]

# 実際の .env に触れずに切替を往復する。
mkdir -p "$TEST_ROOT/scripts/lib" "$TEST_ROOT/.local"
cp "$REPO_ROOT/scripts/lib/common.sh" "$TEST_ROOT/scripts/lib/"
cp "$REPO_ROOT/scripts/select-target.sh" "$TEST_ROOT/scripts/"
cp "$REPO_ROOT/versions.env" "$TEST_ROOT/"
switch="$TEST_ROOT/scripts/select-target.sh"
printf 'first\n' > "$TEST_ROOT/.local/active-target"
printf 'PRIVATE_SETTING=keep\n' > "$TEST_ROOT/.env.first"
printf 'M5_MODEL=Other\nOTHER_SETTING=separate\n' > "$TEST_ROOT/.env.second"
"$switch" second > /dev/null 2>&1
[[ $(env_get M5_USB_SERIAL "$TEST_ROOT/.env.first") == test-serial ]]
[[ $(env_get PRIVATE_SETTING "$TEST_ROOT/.env.first") == keep ]]
[[ -z $(env_get SHARED_SETTING "$TEST_ROOT/.env.first") ]]
[[ $(env_get M5_MODEL "$M5_ENV_FILE") == Other ]]
[[ -z $(env_get M5_USB_SERIAL "$M5_ENV_FILE") ]]
[[ -z $(env_get OTHER_SETTING "$M5_ENV_FILE") ]]
"$switch" first > /dev/null 2>&1
[[ $(env_get SHARED_SETTING "$M5_ENV_FILE") == test-only ]]
[[ $(env_get M5_USB_SERIAL "$M5_ENV_FILE") == test-serial ]]
[[ $(stat -c %a "$TEST_ROOT/.env.first") == 600 ]]
printf 'sample\n' > "$TEST_ROOT/.env.example"
if "$switch" example > /dev/null 2>&1; then
  exit 1
fi
printf 'example\n' > "$TEST_ROOT/.local/active-target"
if "$switch" second > /dev/null 2>&1; then
  exit 1
fi
[[ $(< "$TEST_ROOT/.env.example") == sample ]]

redacted_output=$(printf '%s\n' \
  'Chip type: ESP32-S3' \
  'Serial port /dev/serial/by-id/usb-device-private-id-if00:' \
  'Connected to ESP32-S3 on /dev/serial/by-id/usb-device-private-id-if00:' \
  'MAC: 00:11:22:33:44:55' \
  'Base MAC: 00:11:22:33:44:55' \
  'SerialNumber: private-device-id' \
  'Detected flash size: 16MB' |
  redact_device_identity)
[[ $redacted_output == *'Chip type: ESP32-S3'* ]]
[[ $redacted_output == *'Detected flash size: 16MB'* ]]
[[ $redacted_output != *'00:11:22:33:44:55'* ]]
[[ $redacted_output != *'private-device-id'* ]]
[[ $redacted_output == *'/dev/serial/by-id/[redacted]'* ]]

printf 'M5_UNSUPPORTED=value\n' >> "$M5_ENV_FILE"
if (load_local_env) > /dev/null 2>&1; then
  printf '未対応の.envキーを拒否できませんでした。\n' >&2
  exit 1
fi

printf 'common.sh tests: OK\n'
