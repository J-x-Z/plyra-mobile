// SPDX-License-Identifier: GPL-3.0-only
// wp_fifo_v1. Tie each wait to a surface commit and retire it on the
// presentation from that surface's primary output, not on another screen's
// faster clock. Cached commits stay ordered even when a GPU fence is pending.
#include "display.h"
#include "fifo-protocol.h"
#include <wlr/types/wlr_subcompositor.h>

struct update {
    bool set, wait;
    uint64_t ticket;
};
struct waiter {
    struct wl_list link;
    uint64_t after;
    uint32_t seq;
};
struct fifo {
    struct server *s;
    struct wl_resource *resource;
    struct wl_list link, waiters;
    struct wlr_surface_synced sync;
    struct update current, pending;
    struct wl_listener commit, destroy;
    struct wl_event_source *idle, *timer;
    uint64_t issued, active, staged, retired;
    uint32_t output, seq;
    unsigned waits, escapes;
};

static void drain(void *data) {
    struct fifo *f = data;
    f->idle = NULL;
    while (!wl_list_empty(&f->waiters)) {
        struct waiter *w = wl_container_of(f->waiters.next, w, link);
        if (w->after > f->retired) {
            break;
        }
        uint32_t seq = w->seq;
        wl_list_remove(&w->link);
        free(w);
        wlr_surface_unlock_cached(f->sync.surface, seq);
    }
    if (wl_list_empty(&f->waiters)) {
        wl_event_source_timer_update(f->timer, 0);
    } else {
        wl_event_source_timer_update(f->timer, 180);
    }
}

static void retire(struct fifo *f, uint64_t ticket) {
    if (ticket <= f->retired) {
        return;
    }
    f->retired = ticket;
    if (f->staged <= ticket) {
        f->staged = 0;
    }
    if (!f->idle && !wl_list_empty(&f->waiters)) {
        f->idle = wl_event_loop_add_idle(f->s->loop, drain, f);
    }
}

// A hidden, powered-down or disconnected output must never strand a client.
// This deadline is for liveness only. It does not pace visible windows.
static int progress(void *data) {
    struct fifo *f = data;
    if (!wl_list_empty(&f->waiters)) {
        struct waiter *first = wl_container_of(f->waiters.next, first, link);
        f->escapes++;
        retire(f, first->after);
    }
    return 0;
}

static bool synchronized_subsurface(struct wlr_surface *surface) {
    while (surface) {
        struct wlr_subsurface *sub = wlr_subsurface_try_from_wlr_surface(surface);
        if (!sub) {
            break;
        }
        if (sub->synchronized) {
            return true;
        }
        surface = sub->parent;
    }
    return false;
}

static void client_commit(struct wl_listener *listener, void *data) {
    FROM(fifo, f, commit);
    struct wlr_surface *surface = f->sync.surface;
    if (f->pending.wait && f->issued > f->retired && !synchronized_subsurface(surface)) {
        struct waiter *w = calloc(1, sizeof(*w));
        if (!w) {
            wl_resource_post_no_memory(surface->resource);
            return;
        }
        w->after = f->issued;
        w->seq = wlr_surface_lock_pending(surface);
        if (wl_list_empty(&f->waiters)) {
            wl_event_source_timer_update(f->timer, 180);
        }
        wl_list_insert(f->waiters.prev, &w->link);
        f->waits++;
    }
    if (f->pending.set) {
        f->pending.ticket = ++f->issued;
    }
}

static void move(void *dst, void *src) {
    *(struct update *)dst = *(struct update *)src;
    *(struct update *)src = (struct update){0};
}

static void applied(struct wlr_surface_synced *sync) {
    struct fifo *f = wl_container_of(sync, f, sync);
    if (f->current.ticket) {
        f->active = f->current.ticket;
        if (f->active == 30) {
            wlr_log(WLR_INFO, "PLYRA_FIFO barriers=30 waits=%u liveness=%u", f->waits, f->escapes);
        }
    }
}
static const struct wlr_surface_synced_impl synced = {
    .state_size = sizeof(struct update),
    .move_state = move,
    .commit = applied,
};

struct latch {
    struct output *o;
    uint32_t seq;
};
static void latch(struct wlr_scene_buffer *buffer, int x, int y, void *data) {
    struct latch *ev = data;
    if (buffer->primary_output != ev->o->scene) {
        return;
    }
    struct wlr_scene_surface *ss = wlr_scene_surface_try_from_buffer(buffer);
    if (!ss) {
        return;
    }
    struct fifo *f;
    each(f, &ev->o->s->fifos) if (f->sync.surface == ss->surface && f->active > f->retired && !f->staged) {
        f->output = ev->o->id;
        f->seq = ev->seq;
        f->staged = f->active;
    }
}

void fifo_stage(struct output *o, uint32_t seq) {
    struct fifo *f;
    each(f, &o->s->fifos) if (f->active > f->retired && !f->staged) {
        struct latch ev = {o, seq};
        wlr_scene_output_for_each_buffer(o->scene, latch, &ev);
        break;
    }
}
void fifo_present(struct output *o, uint32_t seq, bool presented) {
    struct fifo *f;
    each(f, &o->s->fifos) if (f->staged && f->output == o->id && f->seq == seq) {
        if (presented) {
            retire(f, f->staged);
        }
        f->staged = 0;
    }
}

static void surface_gone(struct wl_listener *listener, void *data) {
    FROM(fifo, f, destroy);
    if (f->resource) {
        wl_resource_set_user_data(f->resource, NULL);
    }
    DROP(f, destroy);
    DROP(f, commit);
    wl_list_remove(&f->link);
    if (f->idle) {
        wl_event_source_remove(f->idle);
    }
    wl_event_source_remove(f->timer);
    struct waiter *w, *next;
    wl_list_for_each_safe(w, next, &f->waiters, link) {
        wl_list_remove(&w->link);
        free(w);
    }
    wlr_surface_synced_finish(&f->sync);
    if (f->issued) {
        wlr_log(WLR_INFO, "FIFO barriers=%lu waits=%u liveness=%u", (unsigned long)f->issued, f->waits,
                f->escapes);
    }
    free(f);
}

static void object_gone(struct wl_resource *r) {
    struct fifo *f = wl_resource_get_user_data(r);
    if (f) {
        f->resource = NULL;
    }
}

static void destroy(struct wl_client *c, struct wl_resource *r) { wl_resource_destroy(r); }
static struct fifo *require(struct wl_resource *r) {
    struct fifo *f = wl_resource_get_user_data(r);
    if (!f) {
        wl_resource_post_error(r, WP_FIFO_V1_ERROR_SURFACE_DESTROYED, "surface destroyed");
    }
    return f;
}
static void set(struct wl_client *c, struct wl_resource *r) {
    struct fifo *f = require(r);
    if (f) {
        f->pending.set = true;
    }
}
static void wait_barrier(struct wl_client *c, struct wl_resource *r) {
    struct fifo *f = require(r);
    if (f) {
        f->pending.wait = true;
    }
}
static const struct wp_fifo_v1_interface handlers = {
    .destroy = destroy, .set_barrier = set, .wait_barrier = wait_barrier};

static void get(struct wl_client *c, struct wl_resource *mgr, uint32_t id, struct wl_resource *target) {
    struct server *s = wl_resource_get_user_data(mgr);
    struct wlr_surface *surface = wlr_surface_from_resource(target);
    struct fifo *f, *found = NULL;
    each(f, &s->fifos) if (f->sync.surface == surface) {
        found = f;
        break;
    }
    f = found;
    if (f && f->resource) {
        wl_resource_post_error(mgr, WP_FIFO_MANAGER_V1_ERROR_ALREADY_EXISTS, "duplicate FIFO");
        return;
    }
    if (!f) {
        f = calloc(1, sizeof(*f));
        if (!f) {
            wl_client_post_no_memory(c);
            return;
        }
        f->s = s;
        f->timer = wl_event_loop_add_timer(s->loop, progress, f);
        if (!f->timer || !wlr_surface_synced_init(&f->sync, surface, &synced, &f->pending, &f->current)) {
            if (f->timer) {
                wl_event_source_remove(f->timer);
            }
            free(f);
            wl_client_post_no_memory(c);
            return;
        }
        wl_list_init(&f->waiters);
        wl_list_insert(&s->fifos, &f->link);
        WATCH(f, commit, surface->events.client_commit, client_commit);
        WATCH(f, destroy, surface->events.destroy, surface_gone);
    }
    f->resource = wl_resource_create(c, &wp_fifo_v1_interface, 1, id);
    if (!f->resource) {
        wl_client_post_no_memory(c);
        return;
    }
    wl_resource_set_implementation(f->resource, &handlers, f, object_gone);
}
static const struct wp_fifo_manager_v1_interface manager = {.destroy = destroy, .get_fifo = get};
static void bind_manager(struct wl_client *c, void *data, uint32_t version, uint32_t id) {
    struct wl_resource *r = wl_resource_create(c, &wp_fifo_manager_v1_interface, 1, id);
    if (!r) {
        wl_client_post_no_memory(c);
        return;
    }
    wl_resource_set_implementation(r, &manager, data, NULL);
}
bool fifo_init(struct server *s) {
    wl_list_init(&s->fifos);
    return wl_global_create(s->display, &wp_fifo_manager_v1_interface, 1, s, bind_manager);
}

// FVPROV1 8650 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkMDQyYTQwZTY4YmVkNWNlNDFkZDI1NWZjYjdiNTViMTkwNmNjNTVhZTZjMmVmYTI5YjRiNDI1ZDIyYmMyOWI1IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvZmlmby5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZTA1YzgwZWFlNDcwNDZmNzg3ZjY5YjMxNGFhMWRjZmZiMzg1ZmQyOTliN2VmMTc0ODM1NDdkNGI1MDdkZjM1M2RkYWI3ZThkYTBmMmY2M2JmM2ViM2ZkN2Q4ODJhMDhkNDgxYjNiZTdjZDAwOTBjYTBlOThlNWZlMjFhYjAxMDIifV19XQ== FVPROV1-END
