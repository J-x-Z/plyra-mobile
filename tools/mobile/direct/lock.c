// SPDX-License-Identifier: GPL-3.0-only
// ext-session-lock-v1. Only the locker that owns the active lock can unlock.
// A disappearing locker leaves the shields in place until reauthentication.
#include "display.h"
#include <sys/stat.h>
#include <wlr/types/wlr_damage_ring.h>

struct lock_view {
    struct wl_list link;
    struct server *s;
    struct output *o;
    struct wlr_session_lock_surface_v1 *role;
    struct wlr_scene_tree *tree;
    struct wl_listener map, destroy;
};

bool lock_surface_allowed(struct server *s, struct wlr_surface *surface) {
    if (!s->secured) {
        return true;
    }
    if (!s->lock || !surface) {
        return false;
    }
    struct wlr_surface *root = wlr_surface_get_root_surface(surface);
    struct lock_view *v;
    each(v, &s->lock_views) if (v->o && v->role->surface == root && root->mapped) return true;
    return false;
}

void lock_focus(struct server *s) {
    if (!s->secured) {
        return;
    }
    struct lock_view *v, *choice = NULL;
    each(v, &s->lock_views) if (v->o && v->role->surface->mapped) {
        if (!choice || v->o == s->primary) {
            choice = v;
        }
    }
    if (choice) {
        keyboard_enter(s, choice->role->surface);
    } else {
        wlr_seat_keyboard_clear_focus(s->seat);
    }
}

void lock_check(struct server *s) {
    if (!s->lock || s->lock_sent || s->stopping) {
        return;
    }
    struct output *o;
    each(o, &s->outputs) if (!o->dark && !o->covered) return;
    s->lock_sent = true;
    wlr_session_lock_v1_send_locked(s->lock);
    wlr_log(WLR_INFO, "Lock acknowledged after output barrier");
}

static void size_view(struct lock_view *v) {
    struct wlr_box b = v->o->box;
    wlr_scene_node_set_position(&v->tree->node, b.x, b.y);
    wlr_session_lock_surface_v1_configure(v->role, b.width, b.height);
}

void lock_resize(struct server *s, struct output *o) {
    struct lock_view *v;
    each(v, &s->lock_views) if (v->o == o) size_view(v);
}

void lock_remove_output(struct server *s, struct output *o) {
    struct lock_view *v;
    each(v, &s->lock_views) if (v->o == o) {
        v->o = NULL;
        wlr_scene_node_set_enabled(&v->tree->node, false);
    }
    lock_focus(s);
}

static void map_lock(struct wl_listener *listener, void *data) {
    FROM(lock_view, v, map);
    lock_focus(v->s);
}

static void release_view(struct lock_view *v) {
    struct server *s = v->s;
    DROP(v, map);
    DROP(v, destroy);
    wl_list_remove(&v->link);
    wlr_scene_node_destroy(&v->tree->node);
    free(v);
    lock_focus(s);
}

static void destroy_surface(struct wl_listener *listener, void *data) {
    FROM(lock_view, v, destroy);
    release_view(v);
}

static void new_surface(struct wl_listener *listener, void *data) {
    FROM(server, s, lock_surface);
    struct wlr_session_lock_surface_v1 *role = data;
    if (!role->output || !role->output->data) {
        return;
    }
    struct lock_view *v = calloc(1, sizeof(*v));
    if (!v) {
        fail(s, "lock allocation");
        return;
    }
    v->s = s;
    v->o = role->output->data;
    v->role = role;
    v->tree = wlr_scene_tree_create(s->locks);
    wlr_scene_subsurface_tree_create(v->tree, role->surface);
    wl_list_insert(&s->lock_views, &v->link);
    WATCH(v, map, role->surface->events.map, map_lock);
    WATCH(v, destroy, role->events.destroy, destroy_surface);
    size_view(v);
}

static void finish(struct server *s, bool authenticated) {
    DROP(s, unlock);
    DROP(s, lock_destroy);
    DROP(s, lock_surface);
    s->lock = NULL;
    struct lock_view *v, *tmp;
    wl_list_for_each_safe(v, tmp, &s->lock_views, link) release_view(v);
    if (s->stopping) {
        return;
    }
    input_reset(s);
    if (!authenticated) {
        wlr_log(WLR_ERROR, "Locker lost. Retaining shields, Super+L can request a replacement");
        return;
    }
    s->secured = false;
    wlr_scene_node_set_enabled(&s->shields->node, false);
    wlr_scene_node_set_enabled(&s->desktops->node, true);
    wlr_scene_node_set_enabled(&s->apps->node, true);
    if (s->focused && s->focused->mapped && !s->focused->hidden) {
        focus_view(s, s->focused);
    } else {
        focus_output(s, s->primary, false);
    }
    pointer_motion(s, 0);
    publish(s);
}

static void unlocked(struct wl_listener *listener, void *data) {
    FROM(server, s, unlock);
    finish(s, s->lock_sent);
}
static void lock_destroyed(struct wl_listener *listener, void *data) {
    FROM(server, s, lock_destroy);
    finish(s, false);
}
// Only the system locker can replace a lost lock. A random Wayland
// client must not be able to claim the shield and immediately dismiss it.
static bool trusted_locker(struct wlr_session_lock_v1 *role) {
    pid_t pid;
    uid_t uid;
    wl_client_get_credentials(wl_resource_get_client(role->resource), &pid, &uid, NULL);
    if (uid != getuid() || pid <= 0) {
        return false;
    }
    char path[64];
    snprintf(path, sizeof(path), "/proc/%d/exe", (int)pid);
    struct stat want, got;
    return !stat("/usr/bin/swaylock", &want) && !stat(path, &got) && want.st_dev == got.st_dev &&
           want.st_ino == got.st_ino;
}

static void new_lock(struct wl_listener *listener, void *data) {
    FROM(server, s, new_lock);
    struct wlr_session_lock_v1 *lock = data;
    if (s->lock || s->stopping || (s->secured && !trusted_locker(lock))) {
        wlr_session_lock_v1_destroy(lock);
        return;
    }
    s->lock = lock;
    s->secured = true;
    s->lock_sent = false;
    WATCH(s, unlock, lock->events.unlock, unlocked);
    WATCH(s, lock_destroy, lock->events.destroy, lock_destroyed);
    WATCH(s, lock_surface, lock->events.new_surface, new_surface);
    input_reset(s);
    wlr_scene_node_set_enabled(&s->desktops->node, false);
    wlr_scene_node_set_enabled(&s->apps->node, false);
    wlr_scene_node_set_enabled(&s->shields->node, true);
    struct output *o;
    each(o, &s->outputs) {
        o->waiting = false;
        o->covered = false;
        wlr_damage_ring_add_whole(&o->scene->damage_ring);
        wlr_output_schedule_frame(o->wlr);
    }
    publish(s);
    lock_check(s);
}
void lock_init(struct server *s) {
    struct wlr_session_lock_manager_v1 *mgr = wlr_session_lock_manager_v1_create(s->display);
    WATCH(s, new_lock, mgr->events.new_lock, new_lock);
    wlr_scene_node_set_enabled(&s->shields->node, false);
}

// FVPROV1 6386 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzMjg1ZWJkYjhkMDUzYWIwOTMyNmRkNjA1OTkyYzVlZTViM2MyM2UxYWEwZGFjNGRlNWUyYjk5ZDVjZmNmNDI4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvbG9jay5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOTcyM2YyYjcyMjdkMzcwODNlNzU4NWUxM2E4M2Q2NzU1ZGI2YzE0YjA4ZjQ0YzY4ODgzODg4YWZjZmVkYmM1NDU1ZmRmNjAwYjM1NGUzYWM2YTA0MWQzZThiZmZmZWYwYzVmZmEwOTA3Nzg3ZWM3OTlmNzJkZGQyNTVkMGYwMGMifV19XQ== FVPROV1-END
