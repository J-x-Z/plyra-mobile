// SPDX-License-Identifier: GPL-3.0-only
#include "display.h"
#include <linux/input-event-codes.h>
#include <wlr/backend/libinput.h>
#include <wlr/types/wlr_cursor_shape_v1.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_keyboard_group.h>
#include <wlr/types/wlr_pointer.h>
#include <wlr/types/wlr_pointer_constraints_v1.h>
#include <wlr/types/wlr_primary_selection.h>
#include <wlr/types/wlr_primary_selection_v1.h>
#include <wlr/types/wlr_relative_pointer_v1.h>
#include <wlr/types/wlr_touch.h>
#include <wlr/types/wlr_xcursor_manager.h>
#include <wlr/util/edges.h>
#include <wlr/util/region.h>

struct device {
    struct wl_list link;
    struct server *s;
    struct wlr_input_device *dev;
    struct wl_listener destroy;
};
struct contact {
    bool active;
    int32_t id;
    double ox, oy;
};
struct seat_context {
    struct server *s;
    struct wl_list devices;
    struct wlr_keyboard_group *group;
    struct wl_listener key, mods, leave;
    uint32_t super, pending_time;
    bool consumed[KEY_CNT], skip_button[KEY_CNT];
    double grab_ox, grab_oy;
    struct contact contacts[64];
};

static bool activity(struct server *s) {
    bool asleep = s->asleep;
    if (asleep) {
        set_power(s, true);
    }
    wlr_idle_notifier_v1_notify_activity(s->idle, s->seat);
    return asleep;
}

static void lost_constraint(struct wl_listener *listener, void *data) {
    FROM(server, s, constraint_destroy);
    DROP(s, constraint_destroy);
    s->constraint = NULL;
}

static void constrain(struct server *s, struct wlr_surface *surface) {
    struct wlr_pointer_constraint_v1 *c = NULL;
    if (!s->secured && surface && view_from_surface(surface) == s->focused && s->focused) {
        c = wlr_pointer_constraints_v1_constraint_for_surface(s->constraints, surface, s->seat);
    }
    if (s->constraint == c) {
        return;
    }
    if (s->constraint) {
        struct wlr_pointer_constraint_v1 *old = s->constraint;
        DROP(s, constraint_destroy);
        s->constraint = NULL;
        wlr_pointer_constraint_v1_send_deactivated(old);
    }
    if (c) {
        s->constraint = c;
        WATCH(s, constraint_destroy, c->events.destroy, lost_constraint);
        wlr_pointer_constraint_v1_send_activated(c);
    }
}

static void new_constraint(struct wl_listener *listener, void *data) {
    FROM(server, s, new_constraint);
    constrain(s, s->seat->pointer_state.focused_surface);
}

void keyboard_enter(struct server *s, struct wlr_surface *surface) {
    if (!surface || !lock_surface_allowed(s, surface)) {
        return;
    }
    struct wlr_keyboard *kb = &s->input->group->keyboard;
    uint32_t codes[WLR_KEYBOARD_KEYS_CAP], count = 0;
    for (size_t i = 0; i < kb->num_keycodes && !s->secured; i++) {
        uint32_t k = kb->keycodes[i];
        if (k < KEY_CNT && k != s->input->super && !s->input->consumed[k]) {
            codes[count++] = k;
        }
    }
    wlr_seat_keyboard_notify_enter(s->seat, surface, codes, count, &kb->modifiers);
    constrain(s, s->seat->pointer_state.focused_surface);
}

static bool shortcut(struct server *s, uint32_t key) {
    unsigned m = wlr_keyboard_get_modifiers(&s->input->group->keyboard);
    bool super = m & WLR_MODIFIER_LOGO, shift = m & WLR_MODIFIER_SHIFT, alt = m & WLR_MODIFIER_ALT,
         ctrl = m & WLR_MODIFIER_CTRL;
    if (ctrl && alt && s->session &&
        ((key >= KEY_F1 && key <= KEY_F10) || key == KEY_F11 || key == KEY_F12)) {
        wlr_session_change_vt(s->session, key <= KEY_F10 ? 1 + key - KEY_F1 : 11 + key - KEY_F11);
        return true;
    }
    if (super && key == KEY_L && !s->lock) {
        start_action(s, "lock");
        return true;
    }
    if (s->secured) {
        return false;
    }
    if (alt && !ctrl && !super && key == KEY_TAB) {
        focus_cycle(s);
        return true;
    }
    if (super && alt && key == KEY_T) {
        start_action(s, "terminal");
        return true;
    }
    switch (key) {
    case KEY_VOLUMEUP:
        start_action(s, "volume-up");
        return true;
    case KEY_VOLUMEDOWN:
        start_action(s, "volume-down");
        return true;
    case KEY_MUTE:
        start_action(s, "mute");
        return true;
    case KEY_PLAYPAUSE:
        start_action(s, "play");
        return true;
    case KEY_PREVIOUSSONG:
        start_action(s, "prev");
        return true;
    case KEY_NEXTSONG:
        start_action(s, "next");
        return true;
    case KEY_BRIGHTNESSUP:
        start_action(s, "brighter");
        return true;
    case KEY_BRIGHTNESSDOWN:
        start_action(s, "dimmer");
        return true;
    }
    struct view *v = s->focused;
    if (v && !v->shell) {
        if ((key == KEY_F4 && alt) || (key == KEY_Q && super)) {
            close_view(v);
            return true;
        }
        if (super && key == KEY_F) {
            if (shift) {
                v->full = !v->full;
            } else {
                v->maximized = !v->maximized;
            }
            arrange_view(v);
            return true;
        }
        if (super && shift && (key == KEY_LEFT || key == KEY_RIGHT)) {
            struct output *o = v->output;
            if (o) {
                struct wlr_output *next = wlr_output_layout_adjacent_output(
                    s->layout, key == KEY_LEFT ? WLR_DIRECTION_LEFT : WLR_DIRECTION_RIGHT, o->wlr,
                    o->box.x + o->box.width / 2, o->box.y + o->box.height / 2);
                if (next) {
                    move_view(v, next->data);
                }
            }
            return true;
        }
    }
    return false;
}

static void cancel_super(struct seat_context *in) {
    if (in->super) {
        in->consumed[in->super] = true;
    }
    in->super = 0;
}

// Resolve Super on release. A click or chord cancels the bare gesture. This
// preserves the foreground application for system chords including Super+L.
static void key_event(struct wl_listener *listener, void *data) {
    FROM(seat_context, in, key);
    struct server *s = in->s;
    struct wlr_keyboard_key_event *e = data;
    uint32_t k = e->keycode;
    if (k >= KEY_CNT) {
        return;
    }
    bool down = e->state == WL_KEYBOARD_KEY_STATE_PRESSED;
    bool asleep = activity(s);
    if (!down && in->consumed[k]) {
        in->consumed[k] = false;
        return;
    }
    if (down && (asleep || shortcut(s, k))) {
        cancel_super(in);
        in->consumed[k] = true;
        return;
    }
    bool meta = k == KEY_LEFTMETA || k == KEY_RIGHTMETA;
    bool alone = true;
    for (size_t i = 0; i < in->group->keyboard.num_keycodes; i++) {
        if (in->group->keyboard.keycodes[i] != k) {
            alone = false;
        }
    }
    if (!s->secured && in->super && (down || k == in->super)) {
        struct output *o = output_at(s, s->cursor->x, s->cursor->y);
        if (!o) {
            o = s->primary;
        }
        if (o && (!s->focused || s->focused->output != o || !s->focused->shell)) {
            focus_output(s, o, false);
        }
        if (s->focused && s->focused->shell) {
            wlr_seat_keyboard_notify_key(s->seat, in->pending_time, in->super, WL_KEYBOARD_KEY_STATE_PRESSED);
        }
        in->super = 0;
    } else if (!s->secured && meta && down && alone) {
        in->super = k;
        in->pending_time = e->time_msec;
        return;
    }
    if (s->secured && !lock_surface_allowed(s, s->seat->keyboard_state.focused_surface)) {
        return;
    }
    wlr_seat_keyboard_notify_key(s->seat, e->time_msec, k, e->state);
}

static void modifiers(struct wl_listener *listener, void *data) {
    FROM(seat_context, in, mods);
    wlr_seat_keyboard_notify_modifiers(in->s->seat, &in->group->keyboard.modifiers);
}

static void leave_group(struct wl_listener *listener, void *data) {
    FROM(seat_context, in, leave);
    uint32_t *k;
    wl_array_for_each(k, (struct wl_array *)data) if (*k < KEY_CNT) {
        if (*k == in->super) {
            in->super = 0;
        } else if (!in->consumed[*k]) {
            wlr_seat_keyboard_notify_key(in->s->seat, 0, *k, WL_KEYBOARD_KEY_STATE_RELEASED);
        }
        in->consumed[*k] = false;
    }
}

static struct wlr_surface *hit(struct server *s, double x, double y, double *sx, double *sy) {
    struct wlr_scene_node *node = wlr_scene_node_at(&s->scene->tree.node, x, y, sx, sy);
    if (!node || node->type != WLR_SCENE_NODE_BUFFER) {
        return NULL;
    }
    struct wlr_scene_surface *ss = wlr_scene_surface_try_from_buffer(wlr_scene_buffer_from_node(node));
    if (!ss || !lock_surface_allowed(s, ss->surface)) {
        return NULL;
    }
    return ss->surface;
}

void pointer_motion(struct server *s, uint32_t now) {
    if (s->drag && !s->secured) {
        drag_motion(s);
        return;
    }
    struct wlr_seat_pointer_state *state = &s->seat->pointer_state;
    struct wlr_surface *old = state->focused_surface;
    struct seat_context *in = s->input;
    if (state->button_count && old && !wlr_seat_pointer_has_grab(s->seat) && lock_surface_allowed(s, old)) {
        wlr_seat_pointer_notify_motion(s->seat, now, s->cursor->x - in->grab_ox, s->cursor->y - in->grab_oy);
        return;
    }
    double sx, sy;
    struct wlr_surface *surface = hit(s, s->cursor->x, s->cursor->y, &sx, &sy);
    if (old != surface) {
        wlr_cursor_set_xcursor(s->cursor, s->xcursor, "default");
    }
    if (surface) {
        wlr_seat_pointer_notify_enter(s->seat, surface, sx, sy);
        wlr_seat_pointer_notify_motion(s->seat, now, sx, sy);
    } else {
        wlr_seat_pointer_notify_clear_focus(s->seat);
    }
    constrain(s, state->focused_surface);
}

static void motion_delta(struct server *s, struct wlr_input_device *dev, uint32_t t, double dx, double dy) {
    if (s->constraint) {
        if (s->constraint->type == WLR_POINTER_CONSTRAINT_V1_LOCKED) {
            return;
        }
        double x = s->seat->pointer_state.sx, y = s->seat->pointer_state.sy, u, v;
        if (!wlr_region_confine(&s->constraint->region, x, y, x + dx, y + dy, &u, &v)) {
            return;
        }
        dx = u - x;
        dy = v - y;
    }
    wlr_cursor_move(s->cursor, dev, dx, dy);
    pointer_motion(s, t);
}

static void motion(struct wl_listener *listener, void *data) {
    FROM(server, s, motion);
    struct wlr_pointer_motion_event *e = data;
    activity(s);
    if (!s->secured) {
        wlr_relative_pointer_manager_v1_send_relative_motion(s->relative, s->seat,
                                                             (uint64_t)e->time_msec * 1000, e->delta_x,
                                                             e->delta_y, e->unaccel_dx, e->unaccel_dy);
    }
    motion_delta(s, &e->pointer->base, e->time_msec, e->delta_x, e->delta_y);
}

static void absolute(struct wl_listener *listener, void *data) {
    FROM(server, s, absolute);
    struct wlr_pointer_motion_absolute_event *e = data;
    activity(s);
    double x, y;
    wlr_cursor_absolute_to_layout_coords(s->cursor, &e->pointer->base, e->x, e->y, &x, &y);
    motion_delta(s, &e->pointer->base, e->time_msec, x - s->cursor->x, y - s->cursor->y);
}

static void button(struct wl_listener *listener, void *data) {
    FROM(server, s, button);
    struct wlr_pointer_button_event *e = data;
    bool down = e->state == WL_POINTER_BUTTON_STATE_PRESSED;
    bool asleep = activity(s);
    struct seat_context *in = s->input;
    cancel_super(in);
    if (e->button >= KEY_CNT) {
        return;
    }
    if (down && asleep) {
        in->skip_button[e->button] = true;
        return;
    }
    if (!down && in->skip_button[e->button]) {
        in->skip_button[e->button] = false;
        if (s->drag) {
            wlr_xdg_toplevel_set_resizing(s->drag->top, false);
            s->drag = NULL;
            pointer_motion(s, e->time_msec);
        }
        return;
    }
    struct wlr_seat_pointer_state *ps = &s->seat->pointer_state;
    if (down && !ps->button_count) {
        pointer_motion(s, e->time_msec);
        in->grab_ox = s->cursor->x - ps->sx;
        in->grab_oy = s->cursor->y - ps->sy;
        struct view *v = view_from_surface(ps->focused_surface);
        if (v && !s->secured && !wlr_seat_pointer_has_grab(s->seat)) {
            focus_view(s, v);
            if (!v->shell && !v->full && !v->maximized &&
                (wlr_keyboard_get_modifiers(&in->group->keyboard) & WLR_MODIFIER_LOGO) &&
                (e->button == BTN_LEFT || e->button == BTN_RIGHT)) {
                uint32_t edges =
                    (s->cursor->x < v->box.x + v->box.width / 2 ? WLR_EDGE_LEFT : WLR_EDGE_RIGHT) |
                    (s->cursor->y < v->box.y + v->box.height / 2 ? WLR_EDGE_TOP : WLR_EDGE_BOTTOM);
                start_drag(v, e->button == BTN_LEFT ? 0 : edges);
                in->skip_button[e->button] = true;
                return;
            }
        }
    }
    if (!s->secured || lock_surface_allowed(s, ps->focused_surface)) {
        wlr_seat_pointer_notify_button(s->seat, e->time_msec, e->button, e->state);
    }
    if (!down && !ps->button_count) {
        if (s->drag) {
            wlr_xdg_toplevel_set_resizing(s->drag->top, false);
        }
        s->drag = NULL;
        pointer_motion(s, e->time_msec);
    }
}

static void axis(struct wl_listener *listener, void *data) {
    FROM(server, s, axis);
    struct wlr_pointer_axis_event *e = data;
    cancel_super(s->input);
    if (activity(s)) {
        return;
    }
    wlr_seat_pointer_notify_axis(s->seat, e->time_msec, e->orientation, e->delta, e->delta_discrete,
                                 e->source, e->relative_direction);
}

static void frame(struct wl_listener *listener, void *data) {
    FROM(server, s, pointer_frame);
    wlr_seat_pointer_notify_frame(s->seat);
}

static void cursor(struct wl_listener *listener, void *data) {
    FROM(server, s, request_cursor);
    struct wlr_seat_pointer_request_set_cursor_event *e = data;
    if (e->seat_client == s->seat->pointer_state.focused_client &&
        lock_surface_allowed(s, s->seat->pointer_state.focused_surface)) {
        wlr_cursor_set_surface(s->cursor, e->surface, e->hotspot_x, e->hotspot_y);
    }
}

static void shape(struct wl_listener *listener, void *data) {
    FROM(server, s, request_shape);
    struct wlr_cursor_shape_manager_v1_request_set_shape_event *e = data;
    if (e->device_type == WLR_CURSOR_SHAPE_MANAGER_V1_DEVICE_TYPE_POINTER &&
        e->seat_client == s->seat->pointer_state.focused_client &&
        lock_surface_allowed(s, s->seat->pointer_state.focused_surface)) {
        wlr_cursor_set_xcursor(s->cursor, s->xcursor, wlr_cursor_shape_v1_name(e->shape));
    }
}

static struct contact *contact(struct server *s, int32_t id, bool add) {
    struct contact *free_slot = NULL;
    for (unsigned i = 0; i < 64; i++) {
        struct contact *c = &s->input->contacts[i];
        if (c->active && c->id == id) {
            return c;
        }
        if (!c->active) {
            free_slot = c;
        }
    }
    return add ? free_slot : NULL;
}

static void touch_down(struct wl_listener *listener, void *data) {
    FROM(server, s, touch_down);
    struct wlr_touch_down_event *e = data;
    cancel_super(s->input);
    if (activity(s)) {
        return;
    }
    struct contact *c = contact(s, e->touch_id, true);
    if (!c || c->active) {
        return;
    }
    double x, y, sx, sy;
    wlr_cursor_absolute_to_layout_coords(s->cursor, &e->touch->base, e->x, e->y, &x, &y);
    struct wlr_surface *surf = hit(s, x, y, &sx, &sy);
    if (!surf) {
        return;
    }
    struct view *v = view_from_surface(surf);
    if (v && !s->secured) {
        focus_view(s, v);
    }
    if (wlr_seat_touch_notify_down(s->seat, surf, e->time_msec, e->touch_id, sx, sy)) {
        *c = (struct contact){.active = true, .id = e->touch_id, .ox = x - sx, .oy = y - sy};
    }
}

static void touch_motion(struct wl_listener *listener, void *data) {
    FROM(server, s, touch_motion);
    struct wlr_touch_motion_event *e = data;
    struct contact *c = contact(s, e->touch_id, false);
    if (!c || activity(s)) {
        return;
    }
    double x, y;
    wlr_cursor_absolute_to_layout_coords(s->cursor, &e->touch->base, e->x, e->y, &x, &y);
    wlr_seat_touch_notify_motion(s->seat, e->time_msec, e->touch_id, x - c->ox, y - c->oy);
}

static void touch_up(struct wl_listener *listener, void *data) {
    FROM(server, s, touch_up);
    struct wlr_touch_up_event *e = data;
    struct contact *c = contact(s, e->touch_id, false);
    if (!c) {
        return;
    }
    c->active = false;
    wlr_seat_touch_notify_up(s->seat, e->time_msec, e->touch_id);
}

static void cancel_contacts(struct server *s) {
    for (unsigned i = 0; i < 64; i++) {
        struct contact *c = &s->input->contacts[i];
        if (!c->active) {
            continue;
        }
        struct wlr_touch_point *p = wlr_seat_touch_get_point(s->seat, c->id);
        if (p && p->client) {
            wlr_seat_touch_notify_cancel(s->seat, p->client);
        }
        c->active = false;
    }
}

static void touch_cancel(struct wl_listener *listener, void *data) {
    FROM(server, s, touch_cancel);
    cancel_contacts(s);
}
static void touch_frame(struct wl_listener *listener, void *data) {
    FROM(server, s, touch_frame);
    wlr_seat_touch_notify_frame(s->seat);
}

static void selection(struct wl_listener *listener, void *data) {
    FROM(server, s, selection);
    struct wlr_seat_request_set_selection_event *e = data;
    if (!s->secured) {
        wlr_seat_set_selection(s->seat, e->source, e->serial);
    }
}
static void primary_selection(struct wl_listener *listener, void *data) {
    FROM(server, s, primary_selection);
    struct wlr_seat_request_set_primary_selection_event *e = data;
    if (!s->secured) {
        wlr_seat_set_primary_selection(s->seat, e->source, e->serial);
    }
}

static void request_drag(struct wl_listener *listener, void *data) {
    FROM(server, s, request_drag);
    struct wlr_seat_request_start_drag_event *e = data;
    struct wlr_touch_point *point = NULL;
    if (!s->secured && wlr_seat_validate_pointer_grab_serial(s->seat, e->origin, e->serial)) {
        wlr_seat_start_pointer_drag(s->seat, e->drag, e->serial);
    } else if (!s->secured && wlr_seat_validate_touch_grab_serial(s->seat, e->origin, e->serial, &point)) {
        wlr_seat_start_touch_drag(s->seat, e->drag, e->serial, point);
    } else if (e->drag->source) {
        wlr_data_source_destroy(e->drag->source);
    }
}

void input_reset(struct server *s) {
    struct wlr_seat *seat = s->seat;
    if (s->drag) {
        wlr_xdg_toplevel_set_resizing(s->drag->top, false);
    }
    s->drag = NULL;
    constrain(s, NULL);
    if (wlr_seat_pointer_has_grab(seat)) {
        wlr_seat_pointer_end_grab(seat);
    }
    if (wlr_seat_keyboard_has_grab(seat)) {
        wlr_seat_keyboard_end_grab(seat);
    }
    if (wlr_seat_touch_has_grab(seat)) {
        wlr_seat_touch_end_grab(seat);
    }
    cancel_contacts(s);
    struct wlr_keyboard *kb = &s->input->group->keyboard;
    for (size_t i = 0; i < kb->num_keycodes; i++) {
        uint32_t k = kb->keycodes[i];
        if (k < KEY_CNT) {
            s->input->consumed[k] = true;
        }
    }
    cancel_super(s->input);
    for (size_t i = 0; i < seat->pointer_state.button_count; i++) {
        uint32_t k = seat->pointer_state.buttons[i].button;
        if (k < KEY_CNT) {
            s->input->skip_button[k] = true;
        }
    }
    seat->pointer_state.button_count = 0;
    wlr_seat_keyboard_clear_focus(seat);
    wlr_seat_pointer_clear_focus(seat);
    wlr_cursor_set_xcursor(s->cursor, s->xcursor, "default");
}

static void capabilities(struct server *s) {
    struct device *d;
    uint32_t caps = 0;
    each(d, &s->input->devices) {
        if (d->dev->type == WLR_INPUT_DEVICE_POINTER) {
            caps |= WL_SEAT_CAPABILITY_POINTER;
        }
        if (d->dev->type == WLR_INPUT_DEVICE_KEYBOARD) {
            caps |= WL_SEAT_CAPABILITY_KEYBOARD;
        }
        if (d->dev->type == WLR_INPUT_DEVICE_TOUCH) {
            caps |= WL_SEAT_CAPABILITY_TOUCH;
        }
    }
    wlr_seat_set_capabilities(s->seat, caps);
}

void input_layout(struct server *s) {
    struct device *d;
    each(d, &s->input->devices) if (d->dev->type == WLR_INPUT_DEVICE_TOUCH) {
        struct wlr_touch *t = wlr_touch_from_input_device(d->dev);
        struct output *o = t->output_name ? output_named(s, t->output_name) : NULL;
        if (!o) {
            o = output_named(s, "eDP-1");
        }
        if (!o) {
            o = s->primary;
        }
        wlr_cursor_map_input_to_output(s->cursor, d->dev, o ? o->wlr : NULL);
    }
}

static void lost_device(struct wl_listener *listener, void *data) {
    FROM(device, d, destroy);
    struct server *s = d->s;
    wl_list_remove(&d->link);
    DROP(d, destroy);
    if (d->dev->type == WLR_INPUT_DEVICE_TOUCH) {
        cancel_contacts(s);
    }
    free(d);
    if (!s->stopping) {
        capabilities(s);
    }
}

static void attach(struct wl_listener *listener, void *data) {
    FROM(server, s, new_input);
    struct wlr_input_device *dev = data;
    if (dev->type == WLR_INPUT_DEVICE_KEYBOARD) {
        struct wlr_keyboard *kb = wlr_keyboard_from_input_device(dev);
        if (!wlr_keyboard_set_keymap(kb, s->input->group->keyboard.keymap) ||
            !wlr_keyboard_group_add_keyboard(s->input->group, kb)) {
            return;
        }
    } else if (dev->type == WLR_INPUT_DEVICE_POINTER || dev->type == WLR_INPUT_DEVICE_TOUCH) {
        if (dev->type == WLR_INPUT_DEVICE_POINTER && wlr_input_device_is_libinput(dev)) {
            struct libinput_device *li = wlr_libinput_get_device_handle(dev);
            if (libinput_device_config_tap_get_finger_count(li) > 0) {
                libinput_device_config_tap_set_enabled(li, LIBINPUT_CONFIG_TAP_ENABLED);
                libinput_device_config_scroll_set_natural_scroll_enabled(li, 1);
            } else if (libinput_device_config_accel_get_profiles(li) & LIBINPUT_CONFIG_ACCEL_PROFILE_FLAT) {
                libinput_device_config_accel_set_profile(li, LIBINPUT_CONFIG_ACCEL_PROFILE_FLAT);
            }
        }
        wlr_cursor_attach_input_device(s->cursor, dev);
    } else {
        return;
    }
    struct device *d = calloc(1, sizeof(*d));
    if (!d) {
        fail(s, "input allocation");
        return;
    }
    d->dev = dev;
    d->s = s;
    wl_list_insert(&s->input->devices, &d->link);
    WATCH(d, destroy, dev->events.destroy, lost_device);
    input_layout(s);
    capabilities(s);
}

bool input_init(struct server *s) {
    struct seat_context *in = s->input = calloc(1, sizeof(*in));
    if (!in) {
        return false;
    }
    in->s = s;
    wl_list_init(&in->devices);
    s->cursor = wlr_cursor_create();
    s->xcursor = wlr_xcursor_manager_create(NULL, 24);
    s->seat = wlr_seat_create(s->display, s->session ? s->session->seat : "seat0");
    in->group = wlr_keyboard_group_create();
    if (!s->cursor || !s->xcursor || !s->seat || !in->group) {
        return false;
    }
    wlr_cursor_attach_output_layout(s->cursor, s->layout);
    struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    if (!ctx) {
        return false;
    }
    struct xkb_keymap *map = xkb_keymap_new_from_names(ctx, NULL, XKB_KEYMAP_COMPILE_NO_FLAGS);
    xkb_context_unref(ctx);
    if (!map) {
        return false;
    }
    struct wlr_keyboard *kb = &in->group->keyboard;
    bool ok = wlr_keyboard_set_keymap(kb, map);
    xkb_keymap_unref(map);
    if (!ok) {
        return false;
    }
    wlr_keyboard_set_repeat_info(kb, 30, 400);
    wlr_seat_set_keyboard(s->seat, kb);
    WATCH(in, key, kb->events.key, key_event);
    WATCH(in, mods, kb->events.modifiers, modifiers);
    WATCH(in, leave, in->group->events.leave, leave_group);
    s->idle = wlr_idle_notifier_v1_create(s->display);
    s->relative = wlr_relative_pointer_manager_v1_create(s->display);
    s->constraints = wlr_pointer_constraints_v1_create(s->display);
    struct wlr_cursor_shape_manager_v1 *shapes = wlr_cursor_shape_manager_v1_create(s->display, 1);
    wlr_data_device_manager_create(s->display);
    wlr_primary_selection_v1_device_manager_create(s->display);
    WATCH(s, new_constraint, s->constraints->events.new_constraint, new_constraint);
    WATCH(s, new_input, s->backend->events.new_input, attach);
    WATCH(s, motion, s->cursor->events.motion, motion);
    WATCH(s, absolute, s->cursor->events.motion_absolute, absolute);
    WATCH(s, button, s->cursor->events.button, button);
    WATCH(s, axis, s->cursor->events.axis, axis);
    WATCH(s, pointer_frame, s->cursor->events.frame, frame);
    WATCH(s, touch_down, s->cursor->events.touch_down, touch_down);
    WATCH(s, touch_motion, s->cursor->events.touch_motion, touch_motion);
    WATCH(s, touch_up, s->cursor->events.touch_up, touch_up);
    WATCH(s, touch_cancel, s->cursor->events.touch_cancel, touch_cancel);
    WATCH(s, touch_frame, s->cursor->events.touch_frame, touch_frame);
    WATCH(s, request_cursor, s->seat->events.request_set_cursor, cursor);
    WATCH(s, request_shape, shapes->events.request_set_shape, shape);
    WATCH(s, selection, s->seat->events.request_set_selection, selection);
    WATCH(s, primary_selection, s->seat->events.request_set_primary_selection, primary_selection);
    WATCH(s, request_drag, s->seat->events.request_start_drag, request_drag);
    return true;
}
void input_finish(struct server *s) {
    DROP(s->input, key);
    DROP(s->input, mods);
    DROP(s->input, leave);
    DROP(s, motion);
    DROP(s, absolute);
    DROP(s, axis);
    DROP(s, button);
    DROP(s, pointer_frame);
    DROP(s, touch_down);
    DROP(s, touch_motion);
    DROP(s, touch_up);
    DROP(s, touch_frame);
    DROP(s, touch_cancel);
    DROP(s, new_constraint);
    DROP(s, request_shape);
    DROP(s, request_cursor);
    DROP(s, selection);
    DROP(s, primary_selection);
    DROP(s, request_drag);
    wlr_cursor_destroy(s->cursor);
    wlr_xcursor_manager_destroy(s->xcursor);
    wlr_keyboard_group_destroy(s->input->group);
    free(s->input);
}

// FVPROV1 26113 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxOTIwNDAzZjhjNjAxZTA3ZGFkYWE2ZTlkNmFkOGRlYjdkMDdmMzU1MGRkZjQ2NjZmYTFmNjNmZTUyYjIzN2RlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvaW5wdXQuYyJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImM2NzI1MTJhZjg1NDI2ZGUxYzZiMjFjN2VkMWNiYWQ1OWFhZTIwODcxYzU4Y2U3YWY4NzM0YmY3NjJjMmFhNDE4OWJjOGUxYjk3YTM1MTFmZDdlM2IxYTk4OTQ2NDJmODcwZjM2ZWY3OGQxM2IyMWViOGNhYzgxZjRlYWMyNzBmIn1dfV0= FVPROV1-END
