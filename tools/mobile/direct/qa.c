// SPDX-License-Identifier: GPL-3.0-only
// Never linked into the login binary. Accept a trace only on the test
// process's inherited stdin and only with a headless backend.
#include "display.h"
#include <wlr/backend/headless.h>
#include <wlr/interfaces/wlr_keyboard.h>
#include <wlr/interfaces/wlr_pointer.h>
#include <wlr/types/wlr_screencopy_v1.h>

static struct wlr_keyboard kb;
static struct wlr_pointer mouse;
static struct wl_event_source *trace;
static const struct wlr_keyboard_impl ki = {.name = "test-keyboard"};
static const struct wlr_pointer_impl pi = {.name = "test-pointer"};
static bool added;

static bool plug(struct server *s, const char *size) {
    unsigned w, h;
    return sscanf(size, "%ux%u", &w, &h) == 2 && w >= 320 && h >= 240 && w <= 4096 && h <= 4096 &&
           wl_list_length(&s->outputs) < 4 && wlr_headless_add_output(s->backend, w, h);
}
static void replay(struct server *s, const char *line) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    uint32_t t = ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
    unsigned code, value;
    double x, y;
    if (sscanf(line, "key %u %u", &code, &value) == 2 && code < 256 && value <= 1) {
        struct wlr_keyboard_key_event ev = {
            .keycode = code, .state = value, .time_msec = t, .update_state = true};
        wlr_keyboard_notify_key(&kb, &ev);
    } else if (sscanf(line, "pointer %lf %lf", &x, &y) == 2) {
        struct wlr_pointer_motion_event ev = {
            .pointer = &mouse, .time_msec = t, .delta_x = x - s->cursor->x, .delta_y = y - s->cursor->y};
        wl_signal_emit_mutable(&mouse.events.motion, &ev);
        wl_signal_emit_mutable(&mouse.events.frame, &mouse);
    } else if (sscanf(line, "button %u %u", &code, &value) == 2 && code >= 272 && code <= 274 && value <= 1) {
        struct wlr_pointer_button_event ev = {
            .pointer = &mouse, .time_msec = t, .button = code, .state = value};
        wlr_pointer_notify_button(&mouse, &ev);
        wl_signal_emit_mutable(&mouse.events.frame, &mouse);
    } else if (!strncmp(line, "plug ", 5)) {
        plug(s, line + 5);
    } else if (!strncmp(line, "unplug ", 7)) {
        struct output *o = output_named(s, line + 7);
        if (o && wl_list_length(&s->outputs) > 1) {
            wlr_output_destroy(o->wlr);
        }
    } else if (!strcmp(line, "quit")) {
        wl_display_terminate(s->display);
    }
    wlr_log(WLR_INFO, "trace %s pointer %.0f,%.0f keyboard view %u pointer view %u", line, s->cursor->x,
            s->cursor->y, s->focused ? s->focused->id : 0,
            view_from_surface(s->seat->pointer_state.focused_surface)
                ? view_from_surface(s->seat->pointer_state.focused_surface)->id
                : 0);
}

static int consume(int fd, uint32_t mask, void *data) {
    struct server *s = data;
    static char line[128];
    static size_t len;
    char buffer[512];
    ssize_t n = read(fd, buffer, sizeof(buffer));
    if (n <= 0) {
        wl_display_terminate(s->display);
        return 0;
    }
    for (ssize_t i = 0; i < n; i++) {
        if (buffer[i] == '\n') {
            line[len] = 0;
            replay(s, line);
            len = 0;
        } else if (len < sizeof(line) - 1) {
            line[len++] = buffer[i];
        }
    }
    return 0;
}

bool test_init(struct server *s, const char *sizes) {
    if (!s->testing || !wlr_backend_is_headless(s->backend)) {
        return false;
    }
    char *copy = strdup(sizes), *saveptr = NULL;
    bool ok = true;
    for (char *a = strtok_r(copy, ",", &saveptr); a; a = strtok_r(NULL, ",", &saveptr)) {
        if (!plug(s, a)) {
            ok = false;
        }
    }
    free(copy);
    if (!ok) {
        return false;
    }
    wlr_screencopy_manager_v1_create(s->display);
    wlr_keyboard_init(&kb, &ki, "QA keyboard");
    wlr_pointer_init(&mouse, &pi, "QA pointer");
    wl_signal_emit_mutable(&s->backend->events.new_input, &kb.base);
    wl_signal_emit_mutable(&s->backend->events.new_input, &mouse.base);
    added = true;
    trace = wl_event_loop_add_fd(s->loop, STDIN_FILENO, WL_EVENT_READABLE, consume, s);
    return trace;
}

void test_finish(struct server *s) {
    if (trace) {
        wl_event_source_remove(trace);
    }
    if (added) {
        wlr_pointer_finish(&mouse);
        wlr_keyboard_finish(&kb);
    }
}

// FVPROV1 4335 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyYzJiN2RmY2IzYzE3NDI2ZDQyYjg4ZDhkNzE3NDYwMjAzMjUwYzRmNjI2MGZmZmUxOTQ0NTVhMzI5ZDlkMTc4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvcWEuYyJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjY1MGM1YTQ3ZWViMDMxNWQ2NzI5MDA0ZWYzNDg4N2E0YzllZmM4OWQyMTBmMmY5N2UxYTg0OTY0MDZhNTJmN2IyZDQ0NmNiNzNjOGRiNjRmNGVkYjBkNGNhZmZjZDdhMzAzOGNlOGE0Yzc5NzljZjkxYzk5NmFhOThhMjg2MDBiIn1dfV0= FVPROV1-END
