CC      ?= gcc
WARNFLAGS = -std=c11 -Wall -Wextra -Werror
CFLAGS  ?= $(WARNFLAGS) -g $(shell pkg-config --cflags ncurses)
LIBS    ?= $(shell pkg-config --libs ncurses)

SRCDIR  = src
SRCS    = $(SRCDIR)/main.c \
          $(SRCDIR)/ui.c \
          $(SRCDIR)/menu.c \
          $(SRCDIR)/exec.c \
          $(SRCDIR)/conf.c \
          $(SRCDIR)/leds.c \
          $(SRCDIR)/overlays.c \
          $(SRCDIR)/console.c \
          $(SRCDIR)/usb.c \
          $(SRCDIR)/sdcard.c \
          $(SRCDIR)/feeds.c \
          $(SRCDIR)/system.c
OBJS    = $(SRCS:.c=.o)
TARGET  = pico-config
PREFIX  = /usr
SYSTEMD_DIR ?= $(PREFIX)/lib/systemd/system
UDEV_DIR ?= $(PREFIX)/lib/udev/rules.d

CLANG_TIDY ?= clang-tidy
CPPCHECK   ?= cppcheck
SHELLCHECK ?= shellcheck

.PHONY: all clean install uninstall check lint tidy cppcheck shellcheck test

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CC) $(CFLAGS) -o $@ $^ $(LIBS)

$(SRCDIR)/%.o: $(SRCDIR)/%.c
	$(CC) $(CFLAGS) -c -o $@ $<

install: $(TARGET)
	install -Dm755 $(TARGET) $(DESTDIR)$(PREFIX)/bin/$(TARGET)
	# Historical names keep working: the page name in older docs and the
	# short alias people already have in muscle memory.
	ln -sf $(TARGET) $(DESTDIR)$(PREFIX)/bin/calculinux-config
	ln -sf $(TARGET) $(DESTDIR)$(PREFIX)/bin/ccfg
	install -Dm755 scripts/calculinux-leds $(DESTDIR)$(PREFIX)/sbin/calculinux-leds
	install -Dm755 scripts/calculinux-sdclock $(DESTDIR)$(PREFIX)/sbin/calculinux-sdclock
	install -Dm644 config/leds.default $(DESTDIR)/etc/default/leds
	install -Dm644 config/sdcard.default $(DESTDIR)/etc/default/sdcard
	install -Dm644 systemd/calculinux-leds.service \
		$(DESTDIR)$(SYSTEMD_DIR)/calculinux-leds.service
	install -Dm644 systemd/calculinux-sdclock.service \
		$(DESTDIR)$(SYSTEMD_DIR)/calculinux-sdclock.service
	install -Dm644 udev/99-calculinux-sdclock.rules \
		$(DESTDIR)$(UDEV_DIR)/99-calculinux-sdclock.rules

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/$(TARGET)
	rm -f $(DESTDIR)$(PREFIX)/bin/calculinux-config
	rm -f $(DESTDIR)$(PREFIX)/bin/ccfg
	rm -f $(DESTDIR)$(PREFIX)/sbin/calculinux-leds
	rm -f $(DESTDIR)$(PREFIX)/sbin/calculinux-sdclock
	rm -f $(DESTDIR)/etc/default/leds
	rm -f $(DESTDIR)/etc/default/sdcard
	rm -f $(DESTDIR)$(SYSTEMD_DIR)/calculinux-leds.service
	rm -f $(DESTDIR)$(SYSTEMD_DIR)/calculinux-sdclock.service
	rm -f $(DESTDIR)$(UDEV_DIR)/99-calculinux-sdclock.rules

# Compiler-as-linter: catch warnings as errors without linking.
lint:
	$(CC) -fsyntax-only $(WARNFLAGS) -g $(shell pkg-config --cflags ncurses) -I$(SRCDIR) $(SRCS)

tidy:
	$(CLANG_TIDY) $(SRCS) -- $(WARNFLAGS) -g $(shell pkg-config --cflags ncurses) -I$(SRCDIR)

# cppcheck comes from the distro (unpinned), so its check set grows between
# releases. These style families are deliberately not enforced: the sources
# declare locals at the top of each function (the C89-era style used
# throughout this TUI), which trips scope-narrowing and const-pointer advice
# without indicating a defect. Real bug classes stay enabled.
cppcheck:
	$(CPPCHECK) --error-exitcode=1 --std=c11 --enable=warning,style,performance \
		--suppress=missingIncludeSystem \
		--suppress=variableScope \
		--suppress=constParameterPointer \
		--suppress=constVariablePointer \
		--inline-suppr -I$(SRCDIR) $(SRCS)

shellcheck:
	$(SHELLCHECK) -x scripts/calculinux-leds scripts/calculinux-sdclock tests/check.sh

test check:
	bash tests/check.sh

clean:
	rm -f $(OBJS) $(TARGET)
