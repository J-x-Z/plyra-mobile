// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <wayland-server-core.h>
#include <wlr/backend.h>
#include <wlr/backend/session.h>
#include <wlr/render/allocator.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_cursor.h>
#include <wlr/types/wlr_idle_notify_v1.h>
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_scene.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_session_lock_v1.h>
#include <wlr/types/wlr_xdg_shell.h>
#include <wlr/util/log.h>

#define WATCH(obj, field, signal, cb)                                                                        \
    do {                                                                                                     \
        (obj)->field.notify = (cb);                                                                          \
        wl_signal_add(&(signal), &(obj)->field);                                                             \
    } while (0)
#define DROP(obj, field) wl_list_remove(&(obj)->field.link)
#define FROM(type, var, member) struct type *var = wl_container_of(listener, var, member)
#define each(item, list) wl_list_for_each(item, list, link)

struct server;
struct output {
    struct wl_list link;
    struct server *s;
    struct wlr_output *wlr;
    struct wlr_allocator *scanout;
    struct wlr_scene_output *scene;
    struct wlr_box box;
    struct wlr_scene_rect *shield;
    struct wl_listener frame, destroy, request, present;
    unsigned id, frames;
    uint32_t lock_seq;
    bool dark, covered, waiting;
};

struct view {
    struct wl_list link;
    struct server *s;
    struct output *output;
    struct wlr_xdg_toplevel *top;
    struct wlr_scene_tree *tree;
    struct wl_listener map, unmap, commit, destroy, title, maximize, fullscreen, minimize, move, resize;
    uint32_t id;
    pid_t pid;
    bool mapped, shell, hidden, full, maximized;
    struct wlr_box box, saved;
};

struct server {
    struct wl_display *display;
    struct wl_event_loop *loop;
    struct wlr_backend *backend;
    struct wlr_session *session;
    struct wlr_renderer *renderer;
    struct wlr_allocator *allocator;
    struct wlr_scene *scene;
    struct wlr_output_layout *layout;
    struct wlr_scene_output_layout *scene_layout;
    struct wlr_scene_tree *desktops, *apps, *shields, *locks;
    struct wlr_xdg_shell *xdg;
    struct wlr_seat *seat;
    struct wlr_cursor *cursor;
    struct wlr_xcursor_manager *xcursor;
    struct wlr_idle_notifier_v1 *idle;
    struct wlr_relative_pointer_manager_v1 *relative;
    struct wlr_pointer_constraints_v1 *constraints;
    struct wlr_pointer_constraint_v1 *constraint;
    struct wl_listener constraint_destroy, new_constraint;
    struct wl_list outputs, views, peers, fifos;
    struct seat_context *input;
    struct view *focused, *drag;
    struct output *primary;
    double grab_x, grab_y;
    struct wlr_box grab_box;
    uint32_t edges;
    unsigned view_seq, output_seq, changes;
    struct wl_listener new_output, new_input, new_top, new_popup, new_decoration;
    struct wl_listener motion, absolute, axis, button, pointer_frame, request_cursor, request_shape;
    struct wl_listener selection, primary_selection, request_drag, drag_started;
    struct wl_listener touch_down, touch_up, touch_motion, touch_cancel, touch_frame;
    struct wl_listener new_lock, lock_surface, lock_destroy, unlock;
    struct wl_listener renderer_lost, backend_lost, activate;
    struct wlr_session_lock_v1 *lock;
    struct wl_list lock_views;
    bool secured, lock_sent, asleep, stopping, testing, local_scanout, degraded, ready;
    int control_fd, exit_code;
    struct wl_event_source *control, *publish_idle, *startup_timer;
    pid_t shell_pid, helper_pid;
    char bindir[PATH_MAX], dir[PATH_MAX], socket[PATH_MAX];
    const char *wayland;
    char preferred[128];
};

#ifdef PLYRA_QA
bool test_init(struct server *s, const char *sizes);
void test_finish(struct server *s);
#endif
void fail(struct server *s, const char *why);
pid_t launch(struct server *s, const char *const args[], bool shell);
void start_action(struct server *s, const char *action);
void shell_ready(struct server *s);
int control_client(int argc, char **argv);
bool control_init(struct server *s);
void control_close(struct server *s);
void publish(struct server *s);
bool fifo_init(struct server *s);
void fifo_stage(struct output *o, uint32_t seq);
void fifo_present(struct output *o, uint32_t seq, bool presented);
void outputs_init(struct server *s);
struct output *output_at(struct server *s, double x, double y);
struct output *output_named(struct server *s, const char *name);
bool set_power(struct server *s, bool on);
void outputs_arrange(struct server *s);
void windows_init(struct server *s);
void arrange_view(struct view *v);
void focus_view(struct server *s, struct view *v);
void focus_output(struct server *s, struct output *o, bool warp);
void focus_cycle(struct server *s);
void close_view(struct view *v);
void move_view(struct view *v, struct output *o);
void start_drag(struct view *v, uint32_t edges);
void drag_motion(struct server *s);
bool input_init(struct server *s);
void input_finish(struct server *s);
void input_layout(struct server *s);
void keyboard_enter(struct server *s, struct wlr_surface *surface);
void pointer_motion(struct server *s, uint32_t now);
void input_reset(struct server *s);
struct view *view_from_surface(struct wlr_surface *surface);
void lock_init(struct server *s);
void lock_check(struct server *s);
void lock_resize(struct server *s, struct output *o);
void lock_focus(struct server *s);
void lock_remove_output(struct server *s, struct output *o);
bool lock_surface_allowed(struct server *s, struct wlr_surface *surface);

// FVPROV1 5991 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2OGM5MTcyYjMyZWYxYjE4MGQ1ZTY3ODdmNjc4NmE2NWJiZDY5OTVmNTFiNjM1MzRjYTUzYjUyMWYwNjIxY2U3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvZGlzcGxheS5oIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMjUwZThmODJmNDY1NDlkN2VmZWM5MGExYjQzMmVkN2ZlOTg0OTEyYmIwY2Q4MDgxYjcwZmVhZjYxNDk3NmM4NDE5NGE3MTU0MDk0OTA0MWQ2NjY0NDY2ZDY5ZjQxYjE3N2NmYzBmYjRkZjI0OTFjNzUzZWI5ZDUyOTczMTA4MGYifV19XQ== FVPROV1-END
