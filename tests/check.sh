#!/bin/bash
# Self-check: overlay conf edit + calculinux-leds against a fake sysfs tree.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

assert_eq() {
	[ "$1" = "$2" ] || { echo "FAIL: expected '$2' got '$1' ($3)" >&2; exit 1; }
}

assert_file_contains() {
	grep -qF "$2" "$1" || { echo "FAIL: '$1' missing '$2'" >&2; exit 1; }
}

assert_file_not_contains_active() {
	# active (uncommented) line with exact name
	if grep -E "^[[:space:]]*$2([[:space:]]|$)" "$1" >/dev/null; then
		echo "FAIL: '$1' still has active '$2'" >&2
		exit 1
	fi
}

# --- overlay conf ---
CONF="$TMP/device-tree-overlays.conf"
cat >"$CONF" <<'EOF'
# List of device tree overlays.
# ds3231-rtc
# sx1262-lora
EOF

# Build a tiny C helper that links only conf.o — or exercise via a host compile of conf.
# Prefer compiling a minimal harness against conf.c.
cat >"$TMP/overlay_harness.c" <<'EOF'
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "conf.h"

int main(int argc, char **argv)
{
	const char *path, *name, *op;
	if (argc != 4) {
		fprintf(stderr, "usage: %s <conf> <name> enable|disable|check\n", argv[0]);
		return 2;
	}
	path = argv[1];
	name = argv[2];
	op = argv[3];
	if (strcmp(op, "check") == 0)
		return overlay_conf_is_enabled(path, name) ? 0 : 1;
	if (strcmp(op, "enable") == 0)
		return overlay_conf_set(path, name, 1) == 0 ? 0 : 1;
	if (strcmp(op, "disable") == 0)
		return overlay_conf_set(path, name, 0) == 0 ? 0 : 1;
	return 2;
}
EOF

cc -std=c11 -Wall -Wextra -I"$ROOT/src" -o "$TMP/overlay_harness" \
	"$TMP/overlay_harness.c" "$ROOT/src/conf.c"

"$TMP/overlay_harness" "$CONF" ds3231-rtc check && { echo "FAIL: should be disabled"; exit 1; }
"$TMP/overlay_harness" "$CONF" ds3231-rtc enable
"$TMP/overlay_harness" "$CONF" ds3231-rtc check
assert_file_contains "$CONF" "ds3231-rtc"
# ensure not only commented
grep -E '^[[:space:]]*ds3231-rtc([[:space:]]|$)' "$CONF" >/dev/null

"$TMP/overlay_harness" "$CONF" ds3231-rtc disable
"$TMP/overlay_harness" "$CONF" ds3231-rtc check && { echo "FAIL: should be disabled after toggle"; exit 1; }
assert_file_not_contains_active "$CONF" "ds3231-rtc"

# enable absolute-style name with .dtbo suffix
"$TMP/overlay_harness" "$CONF" sx1262-lora.dtbo enable
"$TMP/overlay_harness" "$CONF" sx1262-lora check

# conf_set / conf_get
cat >"$TMP/kv" <<'EOF'
# comment
FOO=bar
BAZ=qux
EOF
cat >"$TMP/kv_harness.c" <<'EOF'
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "conf.h"
int main(void) {
	char buf[64];
	const char *kv = getenv("KV");
	if (!kv) return 9;
	if (!conf_get(kv, "FOO", buf, sizeof(buf))) return 1;
	if (strcmp(buf, "bar") != 0) return 2;
	if (conf_set(kv, "FOO", "xyz") != 0) return 3;
	if (!conf_get(kv, "FOO", buf, sizeof(buf))) return 4;
	if (strcmp(buf, "xyz") != 0) return 5;
	if (conf_set(kv, "NEW", "1") != 0) return 6;
	if (!conf_get(kv, "NEW", buf, sizeof(buf))) return 7;
	if (strcmp(buf, "1") != 0) return 8;
	return 0;
}
EOF
cc -std=c11 -Wall -Wextra -I"$ROOT/src" -o "$TMP/kv_harness" \
	"$TMP/kv_harness.c" "$ROOT/src/conf.c"
KV="$TMP/kv" "$TMP/kv_harness"

# --- calculinux-leds with fake sysfs ---
SYS="$TMP/sys"
mkdir -p "$SYS/class/leds/luckfox_lyra:user_led"
mkdir -p "$SYS/class/leds/picocalc_mfd_led:kbd_backlight"
mkdir -p "$SYS/class/backlight/picocalc-mfd-bkl"
printf 'none timer heartbeat [default-on]\n' >"$SYS/class/leds/luckfox_lyra:user_led/trigger"
printf '1\n' >"$SYS/class/leds/luckfox_lyra:user_led/brightness"
printf 'none [backlight] timer\n' >"$SYS/class/leds/picocalc_mfd_led:kbd_backlight/trigger"
printf '80\n' >"$SYS/class/leds/picocalc_mfd_led:kbd_backlight/brightness"
printf '128\n' >"$SYS/class/backlight/picocalc-mfd-bkl/brightness"
printf '255\n' >"$SYS/class/backlight/picocalc-mfd-bkl/max_brightness"

LEDS="$TMP/leds.default"
cat >"$LEDS" <<'EOF'
LYRA_LED_TRIGGER=none
LYRA_LED_BRIGHTNESS=0
KBD_LED_TRIGGER=timer
KBD_LED_BRIGHTNESS=40
LCD_BRIGHTNESS=200
EOF

chmod +x "$ROOT/scripts/calculinux-leds"
SYSFS_ROOT="$SYS" LEDS_DEFAULT="$LEDS" "$ROOT/scripts/calculinux-leds" apply

assert_eq "$(tr -d '\n' <"$SYS/class/leds/luckfox_lyra:user_led/trigger")" "none" "lyra trigger"
assert_eq "$(tr -d '\n' <"$SYS/class/leds/luckfox_lyra:user_led/brightness")" "0" "lyra brightness"
assert_eq "$(tr -d '\n' <"$SYS/class/leds/picocalc_mfd_led:kbd_backlight/trigger")" "timer" "kbd trigger"
assert_eq "$(tr -d '\n' <"$SYS/class/leds/picocalc_mfd_led:kbd_backlight/brightness")" "40" "kbd brightness"
assert_eq "$(tr -d '\n' <"$SYS/class/backlight/picocalc-mfd-bkl/brightness")" "200" "lcd brightness"

# empty brightness leaves hardware alone
cat >"$LEDS" <<'EOF'
LYRA_LED_TRIGGER=heartbeat
LYRA_LED_BRIGHTNESS=
KBD_LED_TRIGGER=
KBD_LED_BRIGHTNESS=
LCD_BRIGHTNESS=
EOF
printf '99\n' >"$SYS/class/leds/luckfox_lyra:user_led/brightness"
SYSFS_ROOT="$SYS" LEDS_DEFAULT="$LEDS" "$ROOT/scripts/calculinux-leds" apply
assert_eq "$(tr -d '\n' <"$SYS/class/leds/luckfox_lyra:user_led/trigger")" "heartbeat" "lyra heartbeat"
assert_eq "$(tr -d '\n' <"$SYS/class/leds/luckfox_lyra:user_led/brightness")" "99" "lyra brightness preserved"


# --- SD card clock ---
SDD="$TMP/sdcard.default"
SDC="$TMP/mmc1-clock"
printf 'SD_CLOCK_HZ=auto\n' >"$SDD"
printf '25000000\n' >"$SDC"

cat >"$TMP/sdcard_harness.c" <<'EOF'
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "sdcard.h"

int main(int argc, char **argv)
{
	char buf[32];

	if (argc < 2)
		return 2;
	if (strcmp(argv[1], "current") == 0) {
		printf("%d\n", sdcard_current_hz());
		return 0;
	}
	if (strcmp(argv[1], "configured") == 0) {
		printf("%d\n", sdcard_configured_hz());
		return 0;
	}
	if (strcmp(argv[1], "set") == 0 && argc > 2)
		return sdcard_set_configured_hz(atoi(argv[2])) == 0 ? 0 : 1;
	if (strcmp(argv[1], "apply") == 0)
		return sdcard_apply_configured() == 0 ? 0 : 1;
	if (strcmp(argv[1], "format") == 0 && argc > 2) {
		sdcard_format_hz(atoi(argv[2]), buf, sizeof(buf));
		printf("%s\n", buf);
		return 0;
	}
	return 2;
}
EOF
cc -std=c11 -Wall -Wextra -Werror -I"$ROOT/src" \
	-DSDCARD_DEFAULT_PATH="\"$SDD\"" -DSDCARD_CLOCK_PATH="\"$SDC\"" \
	-o "$TMP/sdcard_harness" "$TMP/sdcard_harness.c" "$ROOT/src/sdcard.c" \
	"$ROOT/src/conf.c"

assert_eq "$("$TMP/sdcard_harness" current)" "25000000" "current sd clock"
assert_eq "$("$TMP/sdcard_harness" configured)" "0" "auto by default"
assert_eq "$("$TMP/sdcard_harness" format 6250000)" "6.25 MHz" "format low"
assert_eq "$("$TMP/sdcard_harness" format 0)" "auto" "format auto"

"$TMP/sdcard_harness" set 12500000
assert_eq "$("$TMP/sdcard_harness" configured)" "12500000" "stored sd clock"
assert_file_contains "$SDD" "SD_CLOCK_HZ=12500000"
"$TMP/sdcard_harness" apply
assert_eq "$(tr -d '\n' <"$SDC")" "12500000" "applied sd clock"
assert_eq "$("$TMP/sdcard_harness" current)" "12500000" "current after apply"

# auto clears the override and leaves the live clock alone
"$TMP/sdcard_harness" set 0
assert_eq "$("$TMP/sdcard_harness" configured)" "0" "auto after clear"
"$TMP/sdcard_harness" apply
assert_eq "$(tr -d '\n' <"$SDC")" "12500000" "auto leaves clock alone"
assert_file_contains "$SDD" "SD_CLOCK_HZ=auto"

# Both readers agree on hand-editable config spellings
assert_both_accept() {
	printf '%s\n' "$1" >"$SDD"
	assert_eq "$("$TMP/sdcard_harness" configured)" "$2" \
		"C accepts '$1' -> $2"
	printf '11111111\n' >"$SDC"
	SDCARD_DEFAULT="$SDD" SDCARD_CLOCK="$SDC" \
		"$ROOT/scripts/calculinux-sdclock" apply >/dev/null
	assert_eq "$(tr -d '\n' <"$SDC")" "$2" "script accepts '$1' -> $2"
}
assert_both_reject() {
	printf '%s\n' "$1" >"$SDD"
	assert_eq "$("$TMP/sdcard_harness" configured)" "-1" \
		"C rejects '$1'"
	if "$TMP/sdcard_harness" apply; then
		echo "FAIL: C applied invalid sd clock '$1'" >&2
		exit 1
	fi
	printf '22222222\n' >"$SDC"
	if SDCARD_DEFAULT="$SDD" SDCARD_CLOCK="$SDC" \
		"$ROOT/scripts/calculinux-sdclock" apply >/dev/null 2>&1; then
		echo "FAIL: script accepted invalid sd clock '$1'" >&2
		exit 1
	fi
	assert_eq "$(tr -d '\n' <"$SDC")" "22222222" \
		"script did not write clock for '$1'"
}

assert_both_accept 'SD_CLOCK_HZ="25000000"' 25000000
assert_both_accept "SD_CLOCK_HZ='6250000'" 6250000
assert_both_accept 'SD_CLOCK_HZ=400000' 400000
assert_both_accept 'SD_CLOCK_HZ=25000000' 25000000

assert_both_reject 'SD_CLOCK_HZ=loud'
assert_both_reject 'SD_CLOCK_HZ=25000000 # faster card'
assert_both_reject 'SD_CLOCK_HZ=25000000#fast'
assert_both_reject 'SD_CLOCK_HZ="25000000" # note'
assert_both_reject 'SD_CLOCK_HZ=+12500000'
assert_both_reject 'SD_CLOCK_HZ=00'
assert_both_reject 'SD_CLOCK_HZ=399999'
assert_both_reject 'SD_CLOCK_HZ=25000001'
assert_both_reject 'SD_CLOCK_HZ=99999999999999999999'

# boot helper (calculinux-sdclock) with fake paths
printf '25000000\n' >"$SDC"
printf 'SD_CLOCK_HZ=6250000\n' >"$SDD"
SDCARD_DEFAULT="$SDD" SDCARD_CLOCK="$SDC" \
	"$ROOT/scripts/calculinux-sdclock" apply >/dev/null
assert_eq "$(tr -d '\n' <"$SDC")" "6250000" "sdclock script applied"

printf 'SD_CLOCK_HZ=auto\r\n' >"$SDD"
printf '25000000\n' >"$SDC"
SDCARD_DEFAULT="$SDD" SDCARD_CLOCK="$SDC" \
	"$ROOT/scripts/calculinux-sdclock" apply >/dev/null
assert_eq "$(tr -d '\n' <"$SDC")" "25000000" "sdclock script auto/CRLF is no-op"

printf 'SD_CLOCK_HZ=6250000\r\n' >"$SDD"
SDCARD_DEFAULT="$SDD" SDCARD_CLOCK="$SDC" \
	"$ROOT/scripts/calculinux-sdclock" apply >/dev/null
assert_eq "$(tr -d '\n' <"$SDC")" "6250000" "sdclock script CRLF value"

printf 'SD_CLOCK_HZ=loud\n' >"$SDD"
if SDCARD_DEFAULT="$SDD" SDCARD_CLOCK="$SDC" \
	"$ROOT/scripts/calculinux-sdclock" apply >/dev/null 2>&1; then
	echo "FAIL: sdclock script accepted invalid frequency" >&2
	exit 1
fi


# --- feeds: opkg + cup switched together ---
OPKG="$TMP/base-feeds.conf"
CUP="$TMP/calculinux-update.toml"
cat >"$OPKG" <<'EOF'
src/gz uri-all-0 https://opkg.calculinux.org/ipk/walnascar/continuous/all
src/gz uri-cortexa7t2hf-neon-vfpv4-0 https://opkg.calculinux.org/ipk/walnascar/continuous/cortexa7t2hf-neon-vfpv4
# a comment must survive
src/gz uri-cortexa7hf-neon-vfpv4-0 https://opkg.calculinux.org/ipk/walnascar/continuous/cortexa7hf-neon-vfpv4
src/gz uri-luckfox_lyra-0 https://opkg.calculinux.org/ipk/walnascar/continuous/luckfox_lyra
EOF
cat >"$CUP" <<'EOF'
mirror_base_url = "https://opkg.calculinux.org"
machine = "luckfox-lyra"
download_dir = "/var/cache/calculinux-update"

[[channels]]
name = "Release"
path = "/update/walnascar/release"
enable = false

[[channels]]
name = "Continuous"
path = "/update/walnascar/continuous"
enable = true

[[channels]]
name = "Builds"
path = "/update/walnascar/pr"
enable = false
EOF

cat >"$TMP/feeds_harness.c" <<'EOF'
#include <stdio.h>
#include <string.h>
#include "feeds.h"

int main(int argc, char **argv)
{
	FeedChannel chans[FEEDS_MAX_CHANNELS];
	int n, i;

	if (argc < 2)
		return 2;
	n = feeds_list(chans, FEEDS_MAX_CHANNELS);
	if (strcmp(argv[1], "list") == 0) {
		for (i = 0; i < n; i++)
			printf("%s %s %s\n", chans[i].name, chans[i].opkg_subdir,
			       chans[i].cup_path);
		return n > 0 ? 0 : 1;
	}
	if (strcmp(argv[1], "current") == 0) {
		printf("%d\n", feeds_current());
		return 0;
	}
	if (strcmp(argv[1], "state") == 0) {
		char detail[64];
		FeedState st = feeds_state(detail, sizeof(detail));

		if (st == FEEDS_STATE_AGREE)
			printf("agree %s\n", detail);
		else if (st == FEEDS_STATE_MISMATCH)
			printf("mismatch %s\n", detail);
		else
			printf("unknown %s\n", detail);
		return 0;
	}
	if (strcmp(argv[1], "set") == 0 && argc > 2) {
		for (i = 0; i < n; i++) {
			if (strcmp(chans[i].name, argv[2]) == 0)
				return feeds_set(&chans[i]) == 0 ? 0 : 1;
		}
		return 1;
	}
	return 2;
}
EOF
cc -std=c11 -Wall -Wextra -Werror -I"$ROOT/src" \
	-DOPKG_CONF="\"$OPKG\"" -DCUP_CONF="\"$CUP\"" \
	-o "$TMP/feeds_harness" "$TMP/feeds_harness.c" "$ROOT/src/feeds.c"

assert_eq "$("$TMP/feeds_harness" list | tr '\n' '|')" \
	"Release release /update/walnascar/release|Continuous continuous /update/walnascar/continuous|Builds testing /update/walnascar/pr|" \
	"channel list"
assert_eq "$("$TMP/feeds_harness" current)" "1" "continuous is current"

assert_eq "$("$TMP/feeds_harness" state)" "agree Continuous" "baseline agrees"

# opkg says continuous, cup enables Release: a mismatch must be visible
# rather than silently shown as "current".
awk 'BEGIN {blk = 0}
	/^\[\[channels\]\]/ {blk++}
	/^enable/ {print (blk == 1) ? "enable = true" : "enable = false"; next}
	{print}' "$CUP" >"$CUP.new" && mv "$CUP.new" "$CUP"
assert_eq "$("$TMP/feeds_harness" state)" \
	"mismatch opkg=Continuous cup=Release" "mismatch reported"
"$TMP/feeds_harness" set Continuous
assert_eq "$("$TMP/feeds_harness" state)" "agree Continuous" "agree after fixing"

"$TMP/feeds_harness" set Release
assert_file_contains "$OPKG" "ipk/walnascar/release/all"
assert_file_contains "$OPKG" "ipk/walnascar/release/cortexa7hf-neon-vfpv4"
assert_file_contains "$OPKG" "# a comment must survive"
assert_eq "$(grep -c 'ipk/walnascar/continuous' "$OPKG")" "0" "no continuous left"
assert_eq "$("$TMP/feeds_harness" current)" "0" "release is current"

# exactly one channel enabled, and it is Release
assert_eq "$(grep -c '^enable = true' "$CUP")" "1" "one enabled channel"
assert_file_contains "$CUP" 'mirror_base_url = "https://opkg.calculinux.org"'
awk '/\[\[channels\]\]/{n++} n==1 && /^enable/{print $3}' "$CUP" | grep -qx true \
	|| { echo "FAIL: Release block not enabled" >&2; exit 1; }
assert_eq "$("$TMP/feeds_harness" state)" "agree Release" "agree on release"

# two enabled channels is also a mismatch: nothing says which one wins
sed -i '0,/^enable = false$/s//enable = true/' "$CUP"
case "$("$TMP/feeds_harness" state)" in
mismatch*"2 enabled") ;;
*) echo "FAIL: two enabled channels not reported as mismatch" >&2; exit 1 ;;
esac
"$TMP/feeds_harness" set Release

# switching to the PR channel must use the testing subdir
"$TMP/feeds_harness" set Builds
assert_file_contains "$OPKG" "ipk/walnascar/testing/all"
assert_eq "$("$TMP/feeds_harness" current)" "2" "builds is current"
awk '/\[\[channels\]\]/{n++} n==3 && /^enable/{print $3}' "$CUP" | grep -qx true \
	|| { echo "FAIL: Builds block not enabled" >&2; exit 1; }


# --- timezone file: success and failure are distinguished ---
TZFILE="$TMP/timezone"
cat >"$TMP/tz_harness.c" <<'EOF'
#include "system.h"
int main(int argc, char **argv)
{
	if (argc != 2)
		return 2;
	return system_write_timezone(argv[1]) == 0 ? 0 : 1;
}
EOF
cc -std=c11 -Wall -Wextra -Werror -I"$ROOT/src" \
	-DTIMEZONE_FILE="\"$TZFILE\"" \
	-o "$TMP/tz_harness" "$TMP/tz_harness.c" "$ROOT/src/system.c" "$ROOT/src/exec.c"

"$TMP/tz_harness" Europe/Berlin
assert_eq "$(tr -d '\n' <"$TZFILE")" "Europe/Berlin" "timezone file content"

# An unwritable target must fail, not silently report success.
TZFILE_MISSING="$TMP/nodir/timezone"
cc -std=c11 -Wall -Wextra -Werror -I"$ROOT/src" \
	-DTIMEZONE_FILE="\"$TZFILE_MISSING\"" \
	-o "$TMP/tz_harness_fail" "$TMP/tz_harness.c" "$ROOT/src/system.c" "$ROOT/src/exec.c"
if "$TMP/tz_harness_fail" Europe/Berlin; then
	echo "FAIL: write to missing directory reported success" >&2
	exit 1
fi

echo "OK: all checks passed"
