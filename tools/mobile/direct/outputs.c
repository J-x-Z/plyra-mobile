// SPDX-License-Identifier: GPL-3.0-only
#include "display.h"
#include <json-c/json.h>
#include <wlr/backend/drm.h>
#include <wlr/backend/headless.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_xcursor_manager.h>

// Coordinates are logical pixels. Configured positions are respected unless
// they overlap a live connector. A missing display never leaves a dead gap.
struct profile {
    int w, h, x, y;
    double scale;
    bool positioned, primary;
};

static struct profile profile_for(struct server *s, const char *name) {
    struct profile p = {.scale = 1};
    if (s->testing) {
        return p;
    }
    struct json_object *cfg = json_object_from_file("/etc/plyra-mobile/outputs.json");
    if (!cfg) {
        char path[PATH_MAX];
        if (snprintf(path, sizeof(path), "%s/outputs.json", s->bindir) < (int)sizeof(path)) {
            cfg = json_object_from_file(path);
        }
    }
    if (!cfg) {
        return p;
    }
    struct json_object *item = json_object_object_get(cfg, name);
    if (item && json_object_is_type(item, json_type_object)) {
        p.w = json_object_get_int(json_object_object_get(item, "width"));
        p.h = json_object_get_int(json_object_object_get(item, "height"));
        p.x = json_object_get_int(json_object_object_get(item, "x"));
        p.y = json_object_get_int(json_object_object_get(item, "y"));
        p.positioned = json_object_object_get(item, "x") && json_object_object_get(item, "y") &&
                       p.x >= -32768 && p.x <= 32768 && p.y >= -32768 && p.y <= 32768;
        double scale = json_object_get_double(json_object_object_get(item, "scale"));
        if (scale >= 0.5 && scale <= 4) {
            p.scale = scale;
        }
        p.primary = json_object_get_boolean(json_object_object_get(item, "primary"));
    }
    json_object_put(cfg);
    return p;
}

struct output *output_named(struct server *s, const char *name) {
    struct output *o;
    each(o, &s->outputs) if (!strcmp(o->wlr->name, name)) return o;
    return NULL;
}

struct output *output_at(struct server *s, double x, double y) {
    struct wlr_output *w = wlr_output_layout_output_at(s->layout, x, y);
    return w ? w->data : NULL;
}

static void presented(struct wl_listener *listener, void *data) {
    FROM(output, o, present);
    struct wlr_output_event_present *ev = data;
    fifo_present(o, ev->commit_seq, ev->presented);
    if (ev->presented && o->s->ready) {
        o->frames++;
        if (o->frames == 1 || o->frames == 30) {
            wlr_log(WLR_INFO, "PLYRA_PRESENT output=%s frames=%u", o->wlr->name, o->frames);
        }
    }
    if (!o->s->secured || !o->waiting || ev->commit_seq != o->lock_seq) {
        return;
    }
    o->waiting = false;
    if (ev->presented) {
        o->covered = true;
        lock_check(o->s);
    } else {
        wlr_output_schedule_frame(o->wlr);
    }
}

static void render(struct wl_listener *listener, void *data) {
    FROM(output, o, frame);
    if (o->dark || !o->wlr->enabled || o->s->stopping) {
        return;
    }
    // Headless may present synchronously. Arm the barrier before submission.
    if (o->s->secured && !o->covered && !o->waiting) {
        o->waiting = true;
        o->lock_seq = o->wlr->commit_seq + 1;
    }
    uint32_t seq = o->wlr->commit_seq + 1;
    fifo_stage(o, seq);
    if (!wlr_scene_output_commit(o->scene, NULL)) {
        fifo_present(o, seq, false);
        o->waiting = false;
        wlr_output_schedule_frame(o->wlr);
        return;
    }
    // An empty-damage commit can leave the sequence unchanged.
    if (o->wlr->commit_seq != seq) {
        fifo_present(o, seq, true);
    }
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    wlr_scene_output_send_frame_done(o->scene, &now);
}

static bool light(struct output *o, bool on) {
    if (o->dark == !on) {
        return true;
    }
    struct wlr_output_state state;
    wlr_output_state_init(&state);
    wlr_output_state_set_enabled(&state, on);
    if (on && o->wlr->current_mode) {
        wlr_output_state_set_mode(&state, o->wlr->current_mode);
    }
    bool ok = wlr_output_commit_state(o->wlr, &state);
    wlr_output_state_finish(&state);
    if (ok) {
        o->dark = !on;
        if (on) {
            wlr_output_schedule_frame(o->wlr);
        }
    }
    return ok;
}

bool set_power(struct server *s, bool on) {
    struct output *o;
    bool ok = true;
    each(o, &s->outputs) if (!light(o, on)) ok = false;
    if (!ok && !on) {
        each(o, &s->outputs) light(o, true);
    }
    s->asleep = false;
    each(o, &s->outputs) if (o->dark) s->asleep = true;
    lock_check(s);
    publish(s);
    return ok;
}

static void request_state(struct wl_listener *listener, void *data) {
    FROM(output, o, request);
    struct wlr_output_event_request_state *req = data;
    if (wlr_output_commit_state(o->wlr, req->state)) {
        outputs_arrange(o->s);
    }
}

void outputs_arrange(struct server *s) {
    struct output *o, *first = NULL;
    int edge = 0;
    bool single = wl_list_length(&s->outputs) == 1;
    each(o, &s->outputs) {
        if (!first) {
            first = o;
        }
        struct profile cfg = profile_for(s, o->wlr->name);
        if (cfg.primary && !s->preferred[0]) {
            s->primary = o;
        }
        if (s->preferred[0] && !strcmp(s->preferred, o->wlr->name)) {
            s->primary = o;
        }
        int w, h;
        wlr_output_effective_resolution(o->wlr, &w, &h);
        o->box = (struct wlr_box){.x = edge, .width = w, .height = h};
        if (!single && cfg.positioned) {
            o->box.x = cfg.x;
            o->box.y = cfg.y;
            struct output *other;
            each(other, &s->outputs) {
                if (other == o) {
                    break;
                }
                struct wlr_box overlap;
                if (wlr_box_intersection(&overlap, &other->box, &o->box)) {
                    o->box.x = edge;
                    o->box.y = 0;
                    break;
                }
            }
        }
        if (edge < o->box.x + w) {
            edge = o->box.x + w;
        }
        struct wlr_output_layout_output *lo = wlr_output_layout_add(s->layout, o->wlr, o->box.x, o->box.y);
        if (!lo) {
            fail(s, "output layout");
            return;
        }
        if (!o->scene) {
            o->scene = wlr_scene_output_create(s->scene, o->wlr);
            if (!o->scene) {
                fail(s, "scene output");
                return;
            }
            wlr_scene_output_layout_add_output(s->scene_layout, lo, o->scene);
        }
        wlr_scene_node_set_position(&o->shield->node, o->box.x, o->box.y);
        wlr_scene_rect_set_size(o->shield, w, h);
        lock_resize(s, o);
    }
    if (!s->primary) {
        s->primary = first;
    }
    input_layout(s);
    struct view *v;
    each(v, &s->views) {
        if (!v->output) {
            v->output = s->primary;
        }
        if (v->output && v->mapped) {
            arrange_view(v);
        }
    }
    publish(s);
}

static void removed(struct wl_listener *listener, void *data) {
    FROM(output, o, destroy);
    struct server *s = o->s;
    wl_list_remove(&o->link);
    DROP(o, frame);
    DROP(o, request);
    DROP(o, present);
    DROP(o, destroy);
    bool had_focus = s->focused && s->focused->output == o;
    if (o == s->primary) {
        s->primary = NULL;
    }
    if (!s->stopping) {
        if (!s->primary && !wl_list_empty(&s->outputs)) {
            s->primary = wl_container_of(s->outputs.next, s->primary, link);
        }
        struct view *v;
        each(v, &s->views) if (v->output == o) {
            v->output = v->shell ? NULL : s->primary;
            if (!v->output) {
                wlr_scene_node_set_enabled(&v->tree->node, false);
            }
        }
        lock_remove_output(s, o);
        wlr_scene_node_destroy(&o->shield->node);
        outputs_arrange(s);
        if (!s->secured && had_focus) {
            if (s->primary) {
                focus_output(s, s->primary, true);
            } else {
                focus_view(s, NULL);
            }
        }
        lock_check(s);
    }
    wlr_log(WLR_INFO, "Removed %s", o->wlr->name);
    o->wlr->data = NULL;
    if (o->scanout) {
        wlr_allocator_destroy(o->scanout);
    }
    free(o);
}

static void connected(struct wl_listener *listener, void *data) {
    FROM(server, s, new_output);
    struct wlr_output *w = data;
    if (w->non_desktop) {
        return;
    }
    struct wlr_allocator *local = s->local_scanout ? wlr_allocator_autocreate(w->backend, s->renderer) : NULL;
    struct wlr_allocator *a = s->local_scanout ? local : s->allocator;
    if (!a || !wlr_output_init_render(w, a, s->renderer)) {
        s->degraded = true;
        if (local) {
            wlr_allocator_destroy(local);
        }
        return;
    }
    struct profile p = profile_for(s, w->name);
    struct wlr_output_mode *mode = wlr_output_preferred_mode(w), *m;
    if (p.w > 0 && p.h > 0) {
        each(m, &w->modes) if (m->width == p.w && m->height == p.h &&
                               (!mode || mode->width != p.w || mode->height != p.h ||
                                m->refresh > mode->refresh)) mode = m;
    }
    struct wlr_output_state state;
    wlr_output_state_init(&state);
    wlr_output_state_set_enabled(&state, true);
    if (mode) {
        wlr_output_state_set_mode(&state, mode);
    }
    wlr_output_state_set_scale(&state, p.scale);
    bool ok = wlr_output_commit_state(w, &state);
    if (!ok && mode && mode != wlr_output_preferred_mode(w) && wlr_output_preferred_mode(w)) {
        wlr_output_state_set_mode(&state, wlr_output_preferred_mode(w));
        ok = wlr_output_commit_state(w, &state);
    }
    wlr_output_state_finish(&state);
    if (!ok) {
        wlr_log(WLR_ERROR, "Cannot enable %s", w->name);
        s->degraded = true;
        if (local) {
            wlr_allocator_destroy(local);
        }
        return;
    }
    struct output *o = calloc(1, sizeof(*o));
    if (!o) {
        fail(s, "output allocation");
        return;
    }
    o->id = ++s->output_seq;
    o->wlr = w;
    o->scanout = local;
    o->s = s;
    w->data = o;
    // The cursor plane on a secondary card may not import the primary
    // GPU's format. Composite it in that output's existing render pass.
    if (wlr_output_is_drm(w) && wlr_drm_backend_get_parent(w->backend)) {
        wlr_output_lock_software_cursors(w, true);
        wlr_log(WLR_INFO, "Composited cursor on secondary GPU: %s", w->name);
    }
    wl_list_insert(s->outputs.prev, &o->link);
    o->shield = wlr_scene_rect_create(s->shields, 1, 1, (float[4]){0, 0, 0, 1});
    WATCH(o, frame, w->events.frame, render);
    WATCH(o, present, w->events.present, presented);
    WATCH(o, destroy, w->events.destroy, removed);
    WATCH(o, request, w->events.request_state, request_state);
    outputs_arrange(s);
    wlr_xcursor_manager_load(s->xcursor, w->scale);
    if (s->asleep) {
        light(o, false);
    }
    wlr_output_schedule_frame(w);
    wlr_log(WLR_INFO, "Output %s %dx%d @ %.3f Hz position %d,%d scale %.2f", w->name, w->width, w->height,
            w->refresh / 1000., o->box.x, o->box.y, w->scale);
}
void outputs_init(struct server *s) { WATCH(s, new_output, s->backend->events.new_output, connected); }

// FVPROV1 11389 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4Mjk2ZWQ1YzMyNzNkOWI5NjU2ZmI0YTk3ODgxYzAwZTU2MzkwY2RiNmRkM2VmZmQ0MjA5MjJjZTBmYjI4NTk3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3Qvb3V0cHV0cy5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZDM2NWM2NTdhMjdkYzRkMWUxMGQyMDA1MzdiMjE2NzQ1MTVkNTY0YTkxNTk0NDIxMTI1MDQ0ZDA4ODU5YTNkNTE1OWE5OTU4MTBiYmU2NjZhNzhiM2VhNTNhYTgwZjllY2VjOTBkOTkwMTk0YWM3ZWY1Yjg4YzJhZjczNWRkMDYifV19XQ== FVPROV1-END
