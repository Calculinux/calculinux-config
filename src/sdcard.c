#define _POSIX_C_SOURCE 200809L

#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "conf.h"
#include "sdcard.h"

/* Overridable so the self-test can point them at a scratch tree; the shipped
 * build always uses the defaults. */
#ifndef SDCARD_DEFAULT_PATH
#define SDCARD_DEFAULT_PATH "/etc/default/sdcard"
#endif
#ifndef SDCARD_CLOCK_PATH
#define SDCARD_CLOCK_PATH "/sys/kernel/debug/mmc1/clock"
#endif
#define SDCARD_KEY "SD_CLOCK_HZ"
#define SDCARD_MIN_HZ 400000
#define SDCARD_MAX_HZ 25000000

static int read_hz_file(const char *path)
{
	FILE *f;
	char buf[64];
	char *end;
	long v;

	f = fopen(path, "r");
	if (!f)
		return -1;
	if (!fgets(buf, sizeof(buf), f)) {
		fclose(f);
		return -1;
	}
	fclose(f);
	errno = 0;
	v = strtol(buf, &end, 10);
	if (errno != 0 || end == buf || v <= 0 || v > 200000000L)
		return -1;
	while (*end && isspace((unsigned char)*end))
		end++;
	if (*end != '\0')
		return -1;
	return (int)v;
}

int sdcard_current_hz(void)
{
	return read_hz_file(SDCARD_CLOCK_PATH);
}

static int parse_configured(const char *s)
{
	const char *p;
	char *end;
	long v;

	if (!s || !s[0] || strcmp(s, "auto") == 0 ||
	    strcmp(s, "default") == 0 || strcmp(s, "0") == 0)
		return 0;
	for (p = s; *p; p++) {
		if (!isdigit((unsigned char)*p))
			return -1;
	}
	if (s[0] == '0')
		return -1;
	errno = 0;
	v = strtol(s, &end, 10);
	if (errno != 0 || *end != '\0')
		return -1;
	if (v < SDCARD_MIN_HZ || v > SDCARD_MAX_HZ)
		return -1;
	return (int)v;
}

int sdcard_configured_hz(void)
{
	char buf[32];

	if (!conf_get(SDCARD_DEFAULT_PATH, SDCARD_KEY, buf, sizeof(buf)))
		return 0;
	return parse_configured(buf);
}

int sdcard_set_configured_hz(int hz)
{
	char buf[32];

	if (hz <= 0)
		snprintf(buf, sizeof(buf), "auto");
	else
		snprintf(buf, sizeof(buf), "%d", hz);
	return conf_set(SDCARD_DEFAULT_PATH, SDCARD_KEY, buf);
}

int sdcard_apply_hz(int hz)
{
	FILE *f;
	int rc;

	if (hz <= 0)
		return -1;
	f = fopen(SDCARD_CLOCK_PATH, "w");
	if (!f)
		return -1;
	rc = fprintf(f, "%d\n", hz) < 0 ? -1 : 0;
	if (fclose(f) != 0)
		rc = -1;
	return rc;
}

int sdcard_apply_configured(void)
{
	int hz = sdcard_configured_hz();

	if (hz < 0)
		return -1;
	if (hz == 0)
		return 0;
	return sdcard_apply_hz(hz);
}

void sdcard_format_hz(int hz, char *out, size_t out_len)
{
	if (!out || out_len == 0)
		return;
	if (hz <= 0)
		snprintf(out, out_len, "auto");
	else
		snprintf(out, out_len, "%g MHz", (double)hz / 1000000.0);
}
