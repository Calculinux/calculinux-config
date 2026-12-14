#ifndef FEEDS_H
#define FEEDS_H

#include <stddef.h>

#define FEEDS_MAX_CHANNELS 8
#define FEEDS_NAME_MAX     24
#define FEEDS_PATH_MAX     128

/*
 * A channel is one of the release streams the project publishes. The same
 * choice has to be made twice: opkg reads packages from
 * /etc/opkg/base-feeds.conf, and cup reads update bundles from the channels in
 * /etc/calculinux-update/calculinux-update.toml. Leaving them disagreeing is
 * how a device ends up installing a release bundle onto continuous packages.
 */
typedef struct {
	char name[FEEDS_NAME_MAX];     /* "Release", "Continuous", "Testing" */
	char opkg_subdir[FEEDS_NAME_MAX]; /* ipk/<feed>/<subdir> */
	char cup_path[FEEDS_PATH_MAX];    /* /update/<feed>/<subdir> */
} FeedChannel;

/* Read the choices the image ships with (derived from base-feeds.conf and the
 * cup config). Returns the number of channels found, or 0. */
int feeds_list(FeedChannel *out, int max);

/* Which channel base-feeds.conf currently points at, as an index into the
 * list from feeds_list(), or -1 when it cannot be determined. */
int feeds_current(void);

/*
 * Whether the two configs agree. opkg and cup are separate files, so a device
 * can sit on Continuous packages with Release bundles enabled; showing opkg's
 * channel as "current" without saying so would hide exactly that.
 */
typedef enum {
	FEEDS_STATE_AGREE = 0,
	FEEDS_STATE_MISMATCH,
	FEEDS_STATE_UNKNOWN
} FeedState;

/* Compare what opkg points at with which cup channel(s) are enabled. On
 * MISMATCH or UNKNOWN, `detail` gets a short human description
 * ("opkg=Continuous cup=Release", "cup=2 enabled", ...). */
FeedState feeds_state(char *detail, size_t detail_len);

/* Point opkg and cup at `channel`. Returns 0 on success; on failure nothing is
 * left half-written beyond what a rename already replaced. */
int feeds_set(const FeedChannel *channel);

#endif /* FEEDS_H */
