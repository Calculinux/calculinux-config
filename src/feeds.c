#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "feeds.h"

/* Overridable so the self-test can point them at a scratch tree; the shipped
 * build always uses the defaults. */
#ifndef OPKG_CONF
#define OPKG_CONF  "/etc/opkg/base-feeds.conf"
#endif
#ifndef CUP_CONF
#define CUP_CONF   "/etc/calculinux-update/calculinux-update.toml"
#endif

/*
 * The two configs name the same streams differently: bundles live under
 * /update/<feed>/<stream>/ and packages under /ipk/<feed>/<subdir>/, and the
 * "pr" bundle channel publishes packages to the "testing" subdir.
 */
static void opkg_subdir_for_cup_path(const char *cup_path, char *out, size_t out_len)
{
	const char *base;

	base = strrchr(cup_path, '/');
	base = base ? base + 1 : cup_path;
	if (strcmp(base, "pr") == 0)
		snprintf(out, out_len, "testing");
	else
		snprintf(out, out_len, "%s", base);
}

int feeds_list(FeedChannel *out, int max)
{
	FILE *f;
	char *line = NULL;
	size_t cap = 0;
	int n = 0;
	FeedChannel cur;

	if (!out || max <= 0)
		return 0;
	memset(&cur, 0, sizeof(cur));

	f = fopen(CUP_CONF, "r");
	if (!f)
		return 0;

	while (getline(&line, &cap, f) > 0) {
		char *p = line;
		char value[FEEDS_PATH_MAX];

		while (*p == ' ' || *p == '\t')
			p++;
		if (strncmp(p, "[[channels]]", 12) == 0) {
			if (cur.name[0] && cur.cup_path[0] && n < max) {
				opkg_subdir_for_cup_path(cur.cup_path, cur.opkg_subdir,
							 sizeof(cur.opkg_subdir));
				out[n++] = cur;
			}
			memset(&cur, 0, sizeof(cur));
			continue;
		}
		if (strncmp(p, "name", 4) == 0 && strchr(p, '=')) {
			char *q = strchr(p, '=') + 1;
			while (*q == ' ' || *q == '\t')
				q++;
			snprintf(value, sizeof(value), "%s", q);
			{
				size_t len = strlen(value);
				while (len && (value[len - 1] == '\n' || value[len - 1] == '\r'))
					value[--len] = '\0';
			}
			if (value[0] == '"') {
				size_t len;
				memmove(value, value + 1, strlen(value));
				len = strlen(value);
				if (len && value[len - 1] == '"')
					value[len - 1] = '\0';
			}
			snprintf(cur.name, sizeof(cur.name), "%.*s",
				 (int)(sizeof(cur.name) - 1), value);
		} else if (strncmp(p, "path", 4) == 0 && strchr(p, '=')) {
			char *q = strchr(p, '=') + 1;
			while (*q == ' ' || *q == '\t')
				q++;
			snprintf(value, sizeof(value), "%s", q);
			{
				size_t len = strlen(value);
				while (len && (value[len - 1] == '\n' || value[len - 1] == '\r'))
					value[--len] = '\0';
			}
			if (value[0] == '"') {
				size_t len;
				memmove(value, value + 1, strlen(value));
				len = strlen(value);
				if (len && value[len - 1] == '"')
					value[len - 1] = '\0';
			}
			snprintf(cur.cup_path, sizeof(cur.cup_path), "%.*s",
				 (int)(sizeof(cur.cup_path) - 1), value);
		}
	}
	if (cur.name[0] && cur.cup_path[0] && n < max) {
		opkg_subdir_for_cup_path(cur.cup_path, cur.opkg_subdir,
					 sizeof(cur.opkg_subdir));
		out[n++] = cur;
	}
	free(line);
	fclose(f);
	return n;
}

/* Pull /ipk/<feed>/<subdir>/'s <subdir> out of an opkg source URL. */
static bool opkg_url_subdir(const char *url, char *out, size_t out_len)
{
	const char *ipk = strstr(url, "/ipk/");
	const char *feed_end, *sub_end;

	if (!ipk)
		return false;
	feed_end = strchr(ipk + 5, '/');
	if (!feed_end)
		return false;
	sub_end = strchr(feed_end + 1, '/');
	if (!sub_end)
		return false;
	if ((size_t)(sub_end - feed_end - 1) >= out_len)
		return false;
	memcpy(out, feed_end + 1, (size_t)(sub_end - feed_end - 1));
	out[sub_end - feed_end - 1] = '\0';
	return true;
}

int feeds_current(void)
{
	FeedChannel chans[FEEDS_MAX_CHANNELS];
	FILE *f;
	char *line = NULL;
	size_t cap = 0;
	char subdir[FEEDS_NAME_MAX] = "";
	int n, i;

	f = fopen(OPKG_CONF, "r");
	if (!f)
		return -1;
	while (getline(&line, &cap, f) > 0) {
		char *p = line;

		while (*p == ' ' || *p == '\t')
			p++;
		if (strncmp(p, "src", 3) != 0)
			continue;
		if (opkg_url_subdir(p, subdir, sizeof(subdir)))
			break;
	}
	free(line);
	fclose(f);
	if (!subdir[0])
		return -1;

	n = feeds_list(chans, FEEDS_MAX_CHANNELS);
	for (i = 0; i < n; i++) {
		if (strcmp(chans[i].opkg_subdir, subdir) == 0)
			return i;
	}
	return -1;
}

/* Replace the /ipk/<feed>/<old>/ segment of a source line. */
static int rewrite_opkg_line(const char *line, const char *subdir, char *out,
			     size_t out_len)
{
	const char *ipk = strstr(line, "/ipk/");
	const char *feed_end, *sub_end;
	size_t prefix_len, suffix_len;

	if (!ipk || !(feed_end = strchr(ipk + 5, '/')) ||
	    !(sub_end = strchr(feed_end + 1, '/')))
		return -1;

	prefix_len = (size_t)(feed_end - line) + 1; /* through /ipk/<feed>/ */
	suffix_len = strlen(sub_end);
	if (prefix_len + strlen(subdir) + suffix_len + 1 > out_len)
		return -1;
	memcpy(out, line, prefix_len);
	snprintf(out + prefix_len, out_len - prefix_len, "%s%s", subdir, sub_end);
	return 0;
}

static int write_opkg(const FeedChannel *channel)
{
	FILE *in, *out;
	char tmp[256];
	char *line = NULL;
	size_t cap = 0;
	struct stat st;
	int rc = 0;

	snprintf(tmp, sizeof(tmp), "%s.tmp", OPKG_CONF);
	in = fopen(OPKG_CONF, "r");
	if (!in)
		return -1;
	out = fopen(tmp, "w");
	if (!out) {
		fclose(in);
		return -1;
	}
	while (getline(&line, &cap, in) > 0) {
		char *p = line;
		char rewritten[1024];

		while (*p == ' ' || *p == '\t')
			p++;
		if (strncmp(p, "src", 3) == 0 &&
		    rewrite_opkg_line(line, channel->opkg_subdir, rewritten,
				      sizeof(rewritten)) == 0)
			fputs(rewritten, out);
		else
			fputs(line, out);
	}
	free(line);
	if (fclose(in) != 0)
		rc = -1;
	if (rc == 0 && fclose(out) != 0)
		rc = -1;
	if (rc == 0 && stat(OPKG_CONF, &st) == 0)
		(void)chmod(tmp, st.st_mode & 07777);
	if (rc == 0 && rename(tmp, OPKG_CONF) != 0)
		rc = -1;
	if (rc != 0)
		unlink(tmp);
	return rc;
}

/*
 * Set enable = true on the channel whose path matches and false on the rest,
 * leaving the rest of the file (comments, mirror URL, download dir) alone.
 * The block's path can appear after its enable line, so this reads the file
 * twice instead of patching as it goes.
 */
static int write_cup(const FeedChannel *channel)
{
	FILE *in, *out;
	char tmp[256];
	char *line = NULL;
	size_t cap = 0;
	char *lines[512];
	char block_path[512][FEEDS_PATH_MAX];
	int line_block[512];
	int nlines = 0, blocks = 0, i;
	int cur = -1;
	struct stat st;
	int rc = 0;

	in = fopen(CUP_CONF, "r");
	if (!in)
		return -1;
	while (getline(&line, &cap, in) > 0 && nlines < 512) {
		lines[nlines] = strdup(line);
		if (!lines[nlines]) {
			fclose(in);
			rc = -1;
			goto done;
		}
		{
			char *p = lines[nlines];
			while (*p == ' ' || *p == '\t')
				p++;
			if (strncmp(p, "[[channels]]", 12) == 0) {
				cur = blocks++;
				block_path[cur][0] = '\0';
			} else if (cur >= 0 && strncmp(p, "path", 4) == 0 &&
				   strchr(p, '=')) {
				char *q = strchr(p, '=') + 1;
				while (*q == ' ' || *q == '\t')
					q++;
				snprintf(block_path[cur], FEEDS_PATH_MAX, "%s", q);
				{
					size_t len = strlen(block_path[cur]);
					while (len && (block_path[cur][len - 1] == '\n' ||
						       block_path[cur][len - 1] == '\r'))
						block_path[cur][--len] = '\0';
				}
				if (block_path[cur][0] == '"') {
					size_t len;
					memmove(block_path[cur], block_path[cur] + 1,
						strlen(block_path[cur]));
					len = strlen(block_path[cur]);
					if (len && block_path[cur][len - 1] == '"')
						block_path[cur][len - 1] = '\0';
				}
			}
		}
		line_block[nlines] = cur;
		nlines++;
	}
	fclose(in);
	free(line);
	line = NULL;

	if (blocks == 0) {
		rc = -1;
		goto done;
	}

	snprintf(tmp, sizeof(tmp), "%s.tmp", CUP_CONF);
	out = fopen(tmp, "w");
	if (!out) {
		rc = -1;
		goto done;
	}
	for (i = 0; i < nlines; i++) {
		char *p = lines[i];
		char *trim = p;
		int b = line_block[i];
		int enable;

		while (*trim == ' ' || *trim == '\t')
			trim++;
		enable = (b >= 0 && strcmp(block_path[b], channel->cup_path) == 0);
		if (b >= 0 && strncmp(trim, "enable", 6) == 0 && strchr(trim, '='))
			fprintf(out, "enable = %s\n", enable ? "true" : "false");
		else
			fputs(p, out);
	}
	if (fclose(out) != 0)
		rc = -1;
	if (rc == 0 && stat(CUP_CONF, &st) == 0)
		(void)chmod(tmp, st.st_mode & 07777);
	if (rc == 0 && rename(tmp, CUP_CONF) != 0)
		rc = -1;
	if (rc != 0)
		unlink(tmp);

done:
	for (i = 0; i < nlines; i++)
		free(lines[i]);
	return rc;
}

int feeds_set(const FeedChannel *channel)
{
	if (!channel || !channel->opkg_subdir[0] || !channel->cup_path[0])
		return -1;
	if (write_opkg(channel) != 0)
		return -1;
	return write_cup(channel);
}
