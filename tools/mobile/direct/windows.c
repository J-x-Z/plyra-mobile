// SPDX-License-Identifier: GPL-3.0-only
#include "display.h"
#include <wlr/util/edges.h>
#include <wlr/types/wlr_xdg_activation_v1.h>
#include <wlr/types/wlr_xdg_decoration_v1.h>

struct view *view_from_surface(struct wlr_surface *surface) {
    if (!surface) {
        return NULL;
    }
    struct wlr_surface *root = wlr_surface_get_root_surface(surface);
    while (root) {
        struct wlr_xdg_surface *xdg = wlr_xdg_surface_try_from_wlr_surface(root);
        if (!xdg) {
            return NULL;
        }
        if (xdg->role == WLR_XDG_SURFACE_ROLE_TOPLEVEL) {
            return xdg->data;
        }
        if (xdg->role != WLR_XDG_SURFACE_ROLE_POPUP || !xdg->popup || !xdg->popup->parent) {
            return NULL;
        }
        root = wlr_surface_get_root_surface(xdg->popup->parent);
    }
    return NULL;
}

// Titles select an output only for the child we launched. A matching app_id
// or another client's copied window title never grants desktop privileges.
static struct output *target(struct view *v) {
    if (!v->shell || !v->top->title) {
        return NULL;
    }
    struct output *o;
    each(o, &v->s->outputs) {
        char label[256];
        snprintf(label, sizeof(label), "Plyra · %s · %d", o->wlr->name, v->pid);
        if (strcmp(v->top->title, label) == 0) {
            return o;
        }
        strncat(label, " (DEBUG)", sizeof(label) - strlen(label) - 1);
        if (strcmp(v->top->title, label) == 0) {
            return o;
        }
    }
    return NULL;
}

static int bounded(int value, int low, int high) {
    if (high < low) {
        return low;
    }
    return value < low ? low : value > high ? high : value;
}

static void set_position(struct view *v, int x, int y) {
    v->box.x = x;
    v->box.y = y;
    wlr_scene_node_set_position(&v->tree->node, x, y);
}

void arrange_view(struct view *v) {
    if (v->shell) {
        struct output *o = target(v);
        if (o) {
            v->output = o;
        } else if (v->top->title && !strncmp(v->top->title, "Plyra · ", strlen("Plyra · "))) {
            v->output = NULL;
        }
    }
    struct output *o = v->output;
    if (!o) {
        wlr_scene_node_set_enabled(&v->tree->node, false);
        return;
    }
    struct wlr_box b = o->box;
    if (!v->top->base->initialized) {
        return;
    }
    struct wlr_xdg_toplevel *t = v->top;
    if (v->shell || v->full || v->maximized) {
        if (v->box.width && !v->saved.width && !v->shell) {
            v->saved = v->box;
        }
        v->box = b;
        wlr_xdg_toplevel_set_fullscreen(t, v->shell || v->full);
        wlr_xdg_toplevel_set_maximized(t, !v->shell && v->maximized);
        wlr_xdg_toplevel_set_size(t, b.width, b.height);
        set_position(v, b.x, b.y);
    } else {
        bool center = !v->box.width;
        if (v->saved.width) {
            v->box = v->saved;
            v->saved = (struct wlr_box){0};
        }
        if (center) {
            v->box.width = b.width * 3 / 4;
            v->box.height = b.height * 4 / 5;
            v->box.x = b.x + (b.width - v->box.width) / 2;
            v->box.y = b.y + (b.height - v->box.height) / 2;
        }
        v->box.width = bounded(v->box.width, 1, b.width);
        v->box.height = bounded(v->box.height, 1, b.height);
        v->box.width = bounded(v->box.width, t->current.min_width,
                               t->current.max_width > 0 ? t->current.max_width : b.width);
        v->box.height = bounded(v->box.height, t->current.min_height,
                                t->current.max_height > 0 ? t->current.max_height : b.height);
        set_position(v, bounded(v->box.x, b.x, b.x + b.width - v->box.width),
                     bounded(v->box.y, b.y, b.y + b.height - v->box.height));
        wlr_xdg_toplevel_set_fullscreen(t, false);
        wlr_xdg_toplevel_set_maximized(t, false);
        wlr_xdg_toplevel_set_size(t, v->box.width, v->box.height);
    }
    wlr_scene_node_set_enabled(&v->tree->node, v->mapped && !v->hidden);
}

static struct view *desktop(struct server *s, struct output *o) {
    struct view *v;
    each(v, &s->views) if (v->mapped && v->shell && v->output == o) return v;
    return NULL;
}

void focus_view(struct server *s, struct view *v) {
    if (s->secured || s->stopping || (v && (!v->output || !v->mapped))) {
        return;
    }
    if (v == s->focused && v && !v->hidden &&
        s->seat->keyboard_state.focused_surface == v->top->base->surface) {
        return;
    }
    if (s->focused && s->focused != v && s->focused->mapped) {
        wlr_xdg_toplevel_set_activated(s->focused->top, false);
    }
    s->focused = v;
    if (v) {
        v->hidden = false;
        wlr_scene_node_set_enabled(&v->tree->node, true);
        wlr_scene_node_raise_to_top(&v->tree->node);
        wlr_xdg_toplevel_set_activated(v->top, true);
        keyboard_enter(s, v->top->base->surface);
    } else {
        wlr_seat_keyboard_notify_clear_focus(s->seat);
    }
    publish(s);
}

void focus_output(struct server *s, struct output *o, bool warp) {
    if (!o || s->secured || s->stopping) {
        return;
    }
    struct view *v;
    each(v, &s->views) if (v->output == o && !v->shell && v->mapped) {
        v->hidden = true;
        wlr_scene_node_set_enabled(&v->tree->node, false);
    }
    focus_view(s, desktop(s, o));
    if (warp && output_at(s, s->cursor->x, s->cursor->y) != o) {
        wlr_cursor_warp_closest(s->cursor, NULL, o->box.x + o->box.width * .5, o->box.y + o->box.height * .5);
        pointer_motion(s, 0);
    }
    publish(s);
}

void focus_cycle(struct server *s) {
    struct output *o = s->focused ? s->focused->output : s->primary;
    if (s->secured || !o) {
        return;
    }
    struct view *v, *first = NULL;
    bool next = s->focused == NULL;
    each(v, &s->views) if (v->mapped && v->output == o) {
        if (!first) {
            first = v;
        }
        if (next) {
            first = v;
            break;
        }
        if (s->focused == v) {
            next = true;
        }
    }
    if (!first) {
        return;
    }
    if (first->shell) {
        focus_output(s, o, false);
    } else {
        focus_view(s, first);
    }
}

void close_view(struct view *v) {
    if (v && !v->shell && !v->s->secured) {
        wlr_xdg_toplevel_send_close(v->top);
    }
}

void move_view(struct view *v, struct output *o) {
    if (!o || v->shell || v->s->secured) {
        return;
    }
    v->output = o;
    v->box = v->saved = (struct wlr_box){0};
    arrange_view(v);
    publish(v->s);
}

void start_drag(struct view *v, uint32_t edges) {
    if (!v || v->s->secured || v->shell || v->full || v->maximized) {
        return;
    }
    struct server *s = v->s;
    s->drag = v;
    s->edges = edges;
    s->grab_x = s->cursor->x;
    s->grab_y = s->cursor->y;
    s->grab_box = v->box;
    if (edges) {
        wlr_xdg_toplevel_set_resizing(v->top, true);
    }
}

void drag_motion(struct server *s) {
    struct view *v = s->drag;
    if (!v || !v->mapped) {
        return;
    }
    struct wlr_box b = s->grab_box;
    int dx = s->cursor->x - s->grab_x, dy = s->cursor->y - s->grab_y;
    if (!s->edges) {
        set_position(v, b.x + dx, b.y + dy);
        struct output *o = output_at(s, s->cursor->x, s->cursor->y);
        if (o && v->output != o) {
            v->output = o;
            publish(s);
        }
        return;
    }
    int w = b.width, h = b.height;
    if (s->edges & WLR_EDGE_LEFT) {
        w -= dx;
    }
    if (s->edges & WLR_EDGE_TOP) {
        h -= dy;
    }
    if (s->edges & WLR_EDGE_RIGHT) {
        w += dx;
    }
    if (s->edges & WLR_EDGE_BOTTOM) {
        h += dy;
    }
    struct wlr_xdg_toplevel_state t = v->top->current;
    w = bounded(w, t.min_width > 0 ? t.min_width : 48, t.max_width > 0 ? t.max_width : 16384);
    h = bounded(h, t.min_height > 0 ? t.min_height : 48, t.max_height > 0 ? t.max_height : 16384);
    set_position(v, b.x + ((s->edges & WLR_EDGE_LEFT) ? b.width - w : 0),
                 b.y + ((s->edges & WLR_EDGE_TOP) ? b.height - h : 0));
    v->box.width = w;
    v->box.height = h;
    wlr_xdg_toplevel_set_size(v->top, w, h);
}

static void request_move(struct wl_listener *listener, void *data) {
    FROM(view, v, move);
    struct wlr_xdg_toplevel_move_event *e = data;
    if (v->s->focused == v &&
        wlr_seat_validate_pointer_grab_serial(v->s->seat, v->top->base->surface, e->serial)) {
        start_drag(v, 0);
    }
}

static void request_resize(struct wl_listener *listener, void *data) {
    FROM(view, v, resize);
    struct wlr_xdg_toplevel_resize_event *e = data;
    if (v->s->focused == v &&
        wlr_seat_validate_pointer_grab_serial(v->s->seat, v->top->base->surface, e->serial)) {
        start_drag(v, e->edges);
    }
}

static void mode(struct view *v) {
    v->full = v->top->requested.fullscreen;
    v->maximized = v->top->requested.maximized;
    if (v->top->base->initialized) {
        arrange_view(v);
        wlr_xdg_surface_schedule_configure(v->top->base);
    }
}
static void maximize(struct wl_listener *listener, void *data) {
    FROM(view, v, maximize);
    mode(v);
}
static void fullscreen(struct wl_listener *listener, void *data) {
    FROM(view, v, fullscreen);
    mode(v);
}
static void minimize(struct wl_listener *listener, void *data) {
    FROM(view, v, minimize);
    if (v->shell || v->s->secured) {
        return;
    }
    v->hidden = true;
    wlr_scene_node_set_enabled(&v->tree->node, false);
    if (v == v->s->focused) {
        focus_view(v->s, desktop(v->s, v->output));
    }
    publish(v->s);
}

static void title(struct wl_listener *listener, void *data) {
    FROM(view, v, title);
    if (!v->shell) {
        return;
    }
    struct output *o = target(v);
    if (o && o != v->output) {
        v->output = o;
        arrange_view(v);
        publish(v->s);
        shell_ready(v->s);
    }
}

static void commit(struct wl_listener *listener, void *data) {
    FROM(view, v, commit);
    struct wlr_xdg_surface *x = v->top->base;
    if (x->initial_commit) {
        if (v->shell && target(v)) {
            v->output = target(v);
        }
        mode(v);
        wlr_xdg_surface_schedule_configure(x);
    } else if (v->mapped && !v->shell && !v->full && !v->maximized && x->geometry.width > 0) {
        v->box.width = x->geometry.width;
        v->box.height = x->geometry.height;
    }
}

static void mapped(struct wl_listener *listener, void *data) {
    FROM(view, v, map);
    struct server *s = v->s;
    v->mapped = true;
    if (v->top->parent) {
        struct view *parent = v->top->parent->base->data;
        if (parent) {
            v->output = parent->output;
        }
    }
    if (!v->shell && v->output && !v->full && !v->maximized) {
        struct wlr_box geometry = v->top->base->geometry, bounds = v->output->box;
        if (geometry.width > 0 && geometry.height > 0) {
            v->box = (struct wlr_box){.x = bounds.x + (bounds.width - geometry.width) / 2,
                                      .y = bounds.y + (bounds.height - geometry.height) / 2,
                                      .width = geometry.width,
                                      .height = geometry.height};
        }
    }
    arrange_view(v);
    if (!v->shell || !s->focused || (s->focused->shell && v->output == s->primary)) {
        focus_view(s, v);
    }
    wlr_log(WLR_INFO, "Mapped %s window %u on %s", v->shell ? "desktop" : "client", v->id,
            v->output ? v->output->wlr->name : "offline");
    publish(s);
    shell_ready(s);
}

static void unmap_view(struct view *v) {
    struct server *s = v->s;
    v->mapped = false;
    if (s->drag == v) {
        s->drag = NULL;
    }
    if (s->focused == v) {
        s->focused = NULL;
        struct view *next = NULL, *other;
        each(other, &s->views) if (other->mapped && !other->hidden &&
                                   other->output == v->output) if (!next || !other->shell) next = other;
        if (!s->stopping && !s->secured) {
            focus_view(s, next);
        }
    }
    publish(s);
}

static void unmapped(struct wl_listener *listener, void *data) {
    FROM(view, v, unmap);
    unmap_view(v);
}
static void destroyed(struct wl_listener *listener, void *data) {
    FROM(view, v, destroy);
    if (v->mapped) {
        unmap_view(v);
    }
    DROP(v, commit);
    DROP(v, map);
    DROP(v, unmap);
    DROP(v, destroy);
    DROP(v, title);
    DROP(v, maximize);
    DROP(v, fullscreen);
    DROP(v, minimize);
    DROP(v, move);
    DROP(v, resize);
    v->top->base->data = NULL;
    wl_list_remove(&v->link);
    free(v);
}

static void toplevel(struct wl_listener *listener, void *data) {
    FROM(server, s, new_top);
    struct wlr_xdg_toplevel *top = data;
    struct view *v = calloc(1, sizeof(*v));
    if (!v) {
        fail(s, "view allocation");
        return;
    }
    v->s = s;
    v->id = ++s->view_seq;
    v->top = top;
    wl_client_get_credentials(wl_resource_get_client(top->resource), &v->pid, NULL, NULL);
    v->shell = v->pid == s->shell_pid && !top->parent;
    v->output = s->focused ? s->focused->output : s->primary;
    v->tree = wlr_scene_xdg_surface_create(v->shell ? s->desktops : s->apps, top->base);
    if (!v->tree) {
        free(v);
        fail(s, "surface tree");
        return;
    }
    top->base->data = v;
    wl_list_insert(s->views.prev, &v->link);
    WATCH(v, map, top->base->surface->events.map, mapped);
    WATCH(v, unmap, top->base->surface->events.unmap, unmapped);
    WATCH(v, commit, top->base->surface->events.commit, commit);
    WATCH(v, destroy, top->events.destroy, destroyed);
    WATCH(v, title, top->events.set_title, title);
    WATCH(v, maximize, top->events.request_maximize, maximize);
    WATCH(v, fullscreen, top->events.request_fullscreen, fullscreen);
    WATCH(v, minimize, top->events.request_minimize, minimize);
    WATCH(v, move, top->events.request_move, request_move);
    WATCH(v, resize, top->events.request_resize, request_resize);
}

struct popup {
    struct wlr_xdg_popup *role;
    struct wlr_scene_tree *tree;
    struct wl_listener commit, destroy;
};

static void commit_popup(struct wl_listener *listener, void *data) {
    FROM(popup, p, commit);
    struct wlr_xdg_surface *x = p->role->base;
    if (!x->initial_commit) {
        return;
    }
    struct view *v = view_from_surface(p->role->parent);
    if (v && v->output) {
        struct wlr_box b = v->output->box;
        b.x -= v->box.x;
        b.y -= v->box.y;
        wlr_xdg_popup_unconstrain_from_box(p->role, &b);
    }
    wlr_xdg_surface_schedule_configure(x);
}

static void destroy_popup(struct wl_listener *listener, void *data) {
    FROM(popup, p, destroy);
    DROP(p, commit);
    DROP(p, destroy);
    p->role->base->data = NULL;
    free(p);
}

static void popup_created(struct wl_listener *listener, void *data) {
    struct wlr_xdg_popup *role = data;
    struct wlr_xdg_surface *parent = role->parent ? wlr_xdg_surface_try_from_wlr_surface(role->parent) : NULL;
    if (!parent || !parent->data) {
        wlr_xdg_popup_destroy(role);
        return;
    }
    struct wlr_scene_tree *tree = parent->role == WLR_XDG_SURFACE_ROLE_TOPLEVEL
                                      ? ((struct view *)parent->data)->tree
                                      : ((struct popup *)parent->data)->tree;
    struct popup *p = calloc(1, sizeof(*p));
    if (!p) {
        wlr_xdg_popup_destroy(role);
        return;
    }
    p->role = role;
    p->tree = wlr_scene_xdg_surface_create(tree, role->base);
    role->base->data = p;
    WATCH(p, commit, role->base->surface->events.commit, commit_popup);
    WATCH(p, destroy, role->events.destroy, destroy_popup);
}

static void activate(struct wl_listener *listener, void *data) {
    FROM(server, s, activate);
    struct wlr_xdg_activation_v1_request_activate_event *ev = data;
    if (s->secured || !ev->token || ev->token->seat != s->seat || !ev->token->serial) {
        return;
    }
    struct view *v = view_from_surface(ev->surface);
    if (v && !v->shell && view_from_surface(ev->token->surface) == s->focused) {
        focus_view(s, v);
    }
}

// Shell surfaces cover the output. Standalone clients draw their own
// native header and resize handles.
struct decoration {
    struct wlr_xdg_toplevel_decoration_v1 *role;
    struct wl_listener destroy, request, commit;
};

static void update_decoration(struct decoration *d) {
    struct view *v = d->role->toplevel->base->data;
    if (!d->role->toplevel->base->initialized) {
        return;
    }
    wlr_xdg_toplevel_decoration_v1_set_mode(d->role, v && v->shell
                                                         ? WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE
                                                         : WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE);
}
static void decoration_commit(struct wl_listener *listener, void *data) {
    FROM(decoration, d, commit);
    if (d->role->toplevel->base->initial_commit) {
        update_decoration(d);
    }
}
static void decoration_request(struct wl_listener *listener, void *data) {
    FROM(decoration, d, request);
    update_decoration(d);
}
static void decoration_destroy(struct wl_listener *listener, void *data) {
    FROM(decoration, d, destroy);
    DROP(d, commit);
    DROP(d, request);
    DROP(d, destroy);
    free(d);
}
static void decoration_created(struct wl_listener *listener, void *data) {
    struct wlr_xdg_toplevel_decoration_v1 *role = data;
    struct decoration *d = calloc(1, sizeof(*d));
    if (!d) {
        return;
    }
    d->role = role;
    WATCH(d, request, role->events.request_mode, decoration_request);
    WATCH(d, destroy, role->events.destroy, decoration_destroy);
    WATCH(d, commit, role->toplevel->base->surface->events.commit, decoration_commit);
    update_decoration(d);
}
void windows_init(struct server *s) {
    struct wlr_xdg_decoration_manager_v1 *decor = wlr_xdg_decoration_manager_v1_create(s->display);
    WATCH(s, new_decoration, decor->events.new_toplevel_decoration, decoration_created);
    struct wlr_xdg_activation_v1 *mgr = wlr_xdg_activation_v1_create(s->display);
    WATCH(s, activate, mgr->events.request_activate, activate);
    s->xdg = wlr_xdg_shell_create(s->display, 6);
    WATCH(s, new_top, s->xdg->events.new_toplevel, toplevel);
    WATCH(s, new_popup, s->xdg->events.new_popup, popup_created);
}

// FVPROV1 18450 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzOWE3YjVjZWYyYTA0M2U1MjhjY2E4NTcxMTViMDllNzEyYTVlMWEzZjM5MWNhMmMwZGQxOWFjNGY0OWNjMTIwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3Qvd2luZG93cy5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNTcxNTQ3ZDUxZDAxZThlYTY3YzI3NTcwMzc0NTMxYjg0OWY1NjEzNTk5ODgxODA3MmZhZDFlYjFhZGIyMzZkZDE2NzczNjI0NjYxNGE1YTQwNGUyNzE0OTQyODE2NTdlYTgwOTE5MjZkYmZhYWQxNTQ5YTBkNzcxOTQ0YTBlMDMifV19XQ== FVPROV1-END
