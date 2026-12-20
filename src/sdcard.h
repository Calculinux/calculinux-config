#ifndef SDCARD_H
#define SDCARD_H

#include <stddef.h>

/* Live clock of the external PicoCalc SD slot (mmc1), in Hz, or -1. */
int sdcard_current_hz(void);

/* Frequency saved in /etc/default/sdcard, in Hz.
 * 0 means auto (no override); -1 means the stored value is invalid. */
int sdcard_configured_hz(void);

/* Save an override frequency in /etc/default/sdcard.
 * 0 writes "auto" (the default). Returns 0 on success. */
int sdcard_set_configured_hz(int hz);

/* Write a frequency to the mmc1 debugfs clock file. Returns 0 on success. */
int sdcard_apply_hz(int hz);

/* Apply the saved frequency. Auto is a no-op (the card keeps the speed the
 * kernel negotiated). Returns 0 on success, -1 on invalid config or failure. */
int sdcard_apply_configured(void);

/* Format a frequency for the menu: "25 MHz", "12.5 MHz", "auto". */
void sdcard_format_hz(int hz, char *out, size_t out_len);

#endif /* SDCARD_H */
