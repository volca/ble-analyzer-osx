# WCH BLE Analyzer Pro – capture tool
#
# Linux : sudo apt install libusb-1.0-0-dev      (Debian/Ubuntu)
#         sudo dnf install libusb1-devel         (Fedora)
# macOS : brew install libusb pkg-config
#
# Usage:
#   make                 build ./wch_capture
#   make install         install binary (Linux: also the udev rule)
#   make clean

CC      ?= cc
CFLAGS  ?= -O2 -Wall -Wextra -std=c11
PREFIX  ?= /usr/local

UNAME_S := $(shell uname -s)

# ── libusb discovery ─────────────────────────────────────────────────────
# pkg-config is the portable path: it puts the *parent of libusb.h* on the
# include path on every platform (Linux: /usr/include/libusb-1.0,
# Homebrew: .../include/libusb-1.0).  Fall back to hard-coded locations
# when the .pc file is missing.
PKG_CONFIG    ?= pkg-config
LIBUSB_CFLAGS := $(shell $(PKG_CONFIG) --cflags libusb-1.0 2>/dev/null)
LIBUSB_LIBS   := $(shell $(PKG_CONFIG) --libs   libusb-1.0 2>/dev/null)

ifeq ($(strip $(LIBUSB_LIBS)),)
  ifeq ($(UNAME_S),Darwin)
    LIBUSB_PREFIX ?= $(shell brew --prefix libusb 2>/dev/null || echo /opt/local)
    LIBUSB_CFLAGS := -I$(LIBUSB_PREFIX)/include/libusb-1.0
    LIBUSB_LIBS   := -L$(LIBUSB_PREFIX)/lib -lusb-1.0
  else
    LIBUSB_CFLAGS := -I/usr/include/libusb-1.0
    LIBUSB_LIBS   := -lusb-1.0
  endif
endif

ALL_CFLAGS := $(CFLAGS) $(LIBUSB_CFLAGS)

BUILD_DIR := build
TARGET    := $(BUILD_DIR)/wch_capture
SRCS      := wch_ble_analyzer.c wch_capture.c
OBJS      := $(SRCS:%.c=$(BUILD_DIR)/%.o)

.PHONY: all clean install uninstall

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CC) $(ALL_CFLAGS) -o $@ $^ $(LIBUSB_LIBS)

$(BUILD_DIR)/%.o: %.c wch_ble_analyzer.h | $(BUILD_DIR)
	$(CC) $(ALL_CFLAGS) -c -o $@ $<

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

ifeq ($(UNAME_S),Darwin)
# macOS: no udev and no root needed – IOUSBFamily hands unclaimed vendor
# interfaces straight to user space, so installing the binary is enough.
install: $(TARGET)
	install -d $(DESTDIR)$(PREFIX)/bin
	install -m 755 $(TARGET) $(DESTDIR)$(PREFIX)/bin/wch_capture
	@echo "Installed $(PREFIX)/bin/wch_capture – no udev rule needed on macOS"

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/wch_capture
else
install: $(TARGET)
	install -d $(DESTDIR)$(PREFIX)/bin
	install -m 755 $(TARGET) $(DESTDIR)$(PREFIX)/bin/wch_capture
	install -d $(DESTDIR)/etc/udev/rules.d
	install -m 644 99-wch-ble-analyzer.rules $(DESTDIR)/etc/udev/rules.d/99-wch-ble-analyzer.rules
	@echo "Run: sudo udevadm control --reload-rules && sudo udevadm trigger"

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/wch_capture
	rm -f $(DESTDIR)/etc/udev/rules.d/99-wch-ble-analyzer.rules
endif

clean:
	rm -rf $(BUILD_DIR)
