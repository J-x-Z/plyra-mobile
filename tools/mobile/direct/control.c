// SPDX-License-Identifier: GPL-3.0-only
// The shell reads an atomic snapshot on topology changes. Only explicit actions
// cross the control socket. No arbitrary commands, keystrokes or client titles.
#include "display.h"
#include <fcntl.h>
#include <json-c/json.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>

static void write_snapshot(void *data) {
    struct server *s = data;
    s->publish_idle = NULL;
    struct json_object *doc = json_object_new_object();
    struct json_object *outputs = json_object_new_array(), *windows = json_object_new_array();
    json_object_object_add(doc, "outputs", outputs);
    json_object_object_add(doc, "windows", windows);
    json_object_object_add(doc, "version", json_object_new_int(1));
    json_object_object_add(doc, "generation", json_object_new_int64(++s->changes));
    json_object_object_add(doc, "locked", json_object_new_boolean(s->secured));
    json_object_object_add(doc, "asleep", json_object_new_boolean(s->asleep));
    json_object_object_add(doc, "pid", json_object_new_int(s->shell_pid));
    struct output *o;
    each(o, &s->outputs) {
        struct json_object *obj = json_object_new_object();
        json_object_object_add(obj, "id", json_object_new_int64(o->id));
        json_object_object_add(obj, "name", json_object_new_string(o->wlr->name));
        json_object_object_add(obj, "x", json_object_new_int(o->box.x));
        json_object_object_add(obj, "y", json_object_new_int(o->box.y));
        json_object_object_add(obj, "width", json_object_new_int(o->box.width));
        json_object_object_add(obj, "height", json_object_new_int(o->box.height));
        json_object_object_add(obj, "scale", json_object_new_double(o->wlr->scale));
        json_object_object_add(obj, "primary", json_object_new_boolean(o == s->primary));
        json_object_object_add(obj, "focused",
                               json_object_new_boolean((s->focused ? s->focused->output : s->primary) == o));
        json_object_array_add(outputs, obj);
    }
    struct view *v;
    each(v, &s->views) {
        if (!v->mapped || !v->output || (s->secured && !v->shell)) {
            continue;
        }
        struct json_object *obj = json_object_new_object();
        json_object_object_add(obj, "id", json_object_new_int64(v->id));
        json_object_object_add(obj, "output", json_object_new_string(v->output->wlr->name));
        json_object_object_add(obj, "shell", json_object_new_boolean(v->shell));
        json_object_object_add(obj, "focused", json_object_new_boolean(s->focused == v));
        json_object_object_add(obj, "visible", json_object_new_boolean(!v->hidden));
        const char *app = v->top->app_id;
        if (!v->shell && app && strlen(app) <= 100) {
            json_object_object_add(obj, "app", json_object_new_string(app));
        }
        json_object_array_add(windows, obj);
    }
    int dir = open(s->dir, O_DIRECTORY | O_CLOEXEC | O_RDONLY | O_NOFOLLOW);
    if (dir >= 0) {
        int fd = openat(dir, "state.tmp", O_CLOEXEC | O_CREAT | O_NOFOLLOW | O_WRONLY | O_TRUNC, 0600);
        if (fd >= 0) {
            bool ok = json_object_to_fd(fd, doc, JSON_C_TO_STRING_PLAIN) == 0;
            close(fd);
            if (ok && renameat(dir, "state.tmp", dir, "state.json") < 0) {
                wlr_log_errno(WLR_ERROR, "publish state");
            }
        }
        close(dir);
    }
    json_object_put(doc);
}

void publish(struct server *s) {
    if (!s->publish_idle && !s->stopping && s->dir[0]) {
        s->publish_idle = wl_event_loop_add_idle(s->loop, write_snapshot, s);
    }
}

static bool handle(struct server *s, char *line) {
    if (!strcmp(line, "wake")) {
        return set_power(s, true);
    }
    if (!strcmp(line, "blank")) {
        return set_power(s, false);
    }
    if (s->secured) {
        return false;
    }
    char *arg = strchr(line, ' ');
    if (!arg || !arg[1]) {
        return false;
    }
    *arg++ = 0;
    if (!strcmp(line, "focus") || !strcmp(line, "primary")) {
        struct output *out = output_named(s, arg);
        if (!out) {
            return false;
        }
        if (!strcmp(line, "primary")) {
            s->primary = out;
            snprintf(s->preferred, sizeof(s->preferred), "%s", out->wlr->name);
        }
        focus_output(s, out, true);
        publish(s);
        return true;
    }
    char *end = NULL;
    long id = strtol(arg, &end, 10);
    if (!end || *end || id <= 0 || id > UINT32_MAX) {
        return false;
    }
    struct view *v;
    each(v, &s->views) if (v->id == id && v->mapped && !v->shell) {
        if (!strcmp(line, "select")) {
            focus_view(s, v);
        } else if (!strcmp(line, "close")) {
            close_view(v);
        } else {
            return false;
        }
        return true;
    }
    return false;
}

struct peer {
    struct server *s;
    int fd;
    struct wl_event_source *source, *timer;
    struct wl_list link;
};

static int peer_done(void *data) {
    struct peer *c = data;
    if (c->timer) {
        wl_event_source_remove(c->timer);
    }
    if (c->source) {
        wl_event_source_remove(c->source);
    }
    wl_list_remove(&c->link);
    close(c->fd);
    free(c);
    return 0;
}

static int receive(int fd, uint32_t mask, void *data) {
    struct peer *c = data;
    char buf[192];
    ssize_t n = recv(fd, buf, sizeof(buf), MSG_TRUNC);
    bool ok = false;
    if (n > 0 && n < (ssize_t)sizeof(buf) && !memchr(buf, 0, n)) {
        buf[n] = 0;
        ok = handle(c->s, buf);
    }
    send(fd, ok ? "1" : "0", 1, MSG_NOSIGNAL);
    return peer_done(c);
}

static int accept_peer(int fd, uint32_t mask, void *data) {
    struct server *s = data;
    int sock = accept4(fd, NULL, NULL, SOCK_CLOEXEC | SOCK_NONBLOCK);
    if (sock < 0) {
        return 0;
    }
    struct ucred cred;
    socklen_t len = sizeof(cred);
    if (getsockopt(sock, SOL_SOCKET, SO_PEERCRED, &cred, &len) < 0 || cred.uid != getuid() ||
        wl_list_length(&s->peers) >= 24) {
        close(sock);
        return 0;
    }
    struct peer *c = calloc(1, sizeof(*c));
    if (!c) {
        close(sock);
        return 0;
    }
    c->s = s;
    c->fd = sock;
    wl_list_insert(&s->peers, &c->link);
    c->source = wl_event_loop_add_fd(s->loop, sock, WL_EVENT_READABLE, receive, c);
    c->timer = wl_event_loop_add_timer(s->loop, peer_done, c);
    if (!c->source || !c->timer || wl_event_source_timer_update(c->timer, 500) < 0) {
        peer_done(c);
    }
    return 0;
}

static int channel(const char *path, bool server) {
    struct sockaddr_un un = {.sun_family = AF_UNIX};
    if (!path || strlen(path) >= sizeof(un.sun_path)) {
        return -1;
    }
    strcpy(un.sun_path, path);
    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0) {
        return -1;
    }
    int rc = server ? bind(fd, (struct sockaddr *)&un, sizeof(un))
                    : connect(fd, (struct sockaddr *)&un, sizeof(un));
    if (rc < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

int control_client(int argc, char **argv) {
    if (argc < 3 || argc > 4) {
        return 2;
    }
    int fd = channel(getenv("PLYRA_CONTROL"), false);
    if (fd < 0) {
        return 1;
    }
    char msg[192], answer = 0;
    int n = snprintf(msg, sizeof(msg), "%s%s%s", argv[2], argc == 4 ? " " : "", argc == 4 ? argv[3] : "");
    struct pollfd p = {.fd = fd, .events = POLLIN};
    bool ok = n > 0 && n < (int)sizeof(msg) && send(fd, msg, n, MSG_NOSIGNAL) == n && poll(&p, 1, 800) == 1 &&
              recv(fd, &answer, 1, 0) == 1 && answer == '1';
    close(fd);
    return ok ? 0 : 1;
}

bool control_init(struct server *s) {
    wl_list_init(&s->peers);
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    struct stat st;
    if (!runtime || runtime[0] != '/' || lstat(runtime, &st) || st.st_uid != getuid() ||
        !S_ISDIR(st.st_mode) || (st.st_mode & 0077)) {
        return false;
    }
    if (snprintf(s->dir, sizeof(s->dir), "%s/plyra-XXXXXX", runtime) >= (int)sizeof(s->dir) ||
        !mkdtemp(s->dir)) {
        return false;
    }
    if (snprintf(s->socket, sizeof(s->socket), "%s/control", s->dir) >= (int)sizeof(s->socket)) {
        return false;
    }
    s->control_fd = channel(s->socket, true);
    if (s->control_fd < 0 || listen(s->control_fd, 8) < 0) {
        return false;
    }
    s->control = wl_event_loop_add_fd(s->loop, s->control_fd, WL_EVENT_READABLE, accept_peer, s);
    return s->control && !setenv("PLYRA_CONTROL", s->socket, 1) && !setenv("PLYRA_STATE_DIR", s->dir, 1) &&
           !setenv("PLYRA_SESSION_DIR", s->bindir, 1);
}

void control_close(struct server *s) {
    if (s->publish_idle) {
        wl_event_source_remove(s->publish_idle);
    }
    if (s->control) {
        wl_event_source_remove(s->control);
    }
    struct peer *c, *next;
    wl_list_for_each_safe(c, next, &s->peers, link) peer_done(c);
    if (s->control_fd >= 0) {
        close(s->control_fd);
    }
    int dir = open(s->dir, O_DIRECTORY | O_CLOEXEC | O_RDONLY | O_NOFOLLOW);
    if (dir >= 0) {
        unlinkat(dir, "control", 0);
        unlinkat(dir, "state.json", 0);
        unlinkat(dir, "state.tmp", 0);
        close(dir);
        rmdir(s->dir);
    }
}

// FVPROV1 9304 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4NTVkMjk0NzNjNzVmMzc2NDFlZDMzZWVkNDRiNGNmOTRjZTRlNzljMTkyZmY0N2VjNWM3YzVkZTM3NjU1MmNiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvY29udHJvbC5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiY2M3NTNkNDY2ZmRjMDg1ZjUwMTFjMmZjNmJmYmEzZjYwYzc5NDI4MDVkMDU1ODgzYmFhNGQzZjY0NzE1MWRkMmFiOWZhNGFiNzdkMTZlM2ZiYzUzYzFjMWZhNzk4ZDJiNjIxMzVhNDc0Njc1ZDkxN2JmNWQ1NGI3ODA2ZmQ5MDIifV19XQ== FVPROV1-END
