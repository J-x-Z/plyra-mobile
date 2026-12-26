# SPDX-License-Identifier: GPL-3.0-only
CC ?= cc
PKGS = wlroots-0.20 wayland-server xkbcommon json-c libinput
CPPFLAGS += -DWLR_USE_UNSTABLE -D_GNU_SOURCE $(shell pkg-config --cflags $(PKGS))
CFLAGS ?= -O2 -g
CFLAGS += -std=c11 -Wall -Wextra -Wno-unused-parameter -Werror=implicit-function-declaration -Werror=incompatible-pointer-types -MMD -MP
LDLIBS += $(shell pkg-config --libs $(PKGS)) -lm
FIFO_XML = $(shell pkg-config --variable=pkgdatadir wayland-protocols)/staging/fifo/fifo-v1.xml
OBJ = main.o outputs.o windows.o input.o lock.o control.o fifo.o fifo-protocol.o
all: plyra-display
plyra-display: $(OBJ)
	$(CC) $(LDFLAGS) -o $@ $^ $(LDLIBS)
fifo-protocol.h: $(FIFO_XML)
	wayland-scanner server-header $< $@
fifo-protocol.c: $(FIFO_XML)
	wayland-scanner private-code $< $@
fifo.o: fifo-protocol.h

# Compile the isolation-only fixture separately, never reuse a QA main.o for login.
plyra-display-qa: qa.o main-qa.o $(filter-out main.o,$(OBJ))
	$(CC) $(LDFLAGS) -o $@ $^ $(LDLIBS)
main-qa.o: main.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -DPLYRA_QA -c $< -o $@
qa.o: CPPFLAGS += -DPLYRA_QA
-include $(OBJ:.o=.d) qa.d main-qa.d
clean:
	$(RM) fifo-protocol.c fifo-protocol.h $(OBJ) $(OBJ:.o=.d) plyra-display qa.o qa.d main-qa.o main-qa.d plyra-display-qa
.PHONY: all clean
