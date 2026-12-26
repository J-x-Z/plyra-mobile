// SPDX-License-Identifier: GPL-3.0-only
// Plyra's login process owns the Wayland display, seat and DRM outputs.
// Nested backends are deliberately unavailable in a login session.
#include "display.h"
#include <fcntl.h>
#include <signal.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <wlr/backend/drm.h>
#include <wlr/backend/libinput.h>
#include <wlr/backend/multi.h>
#include <wlr/render/drm_format_set.h>
#include <wlr/types/wlr_alpha_modifier_v1.h>
#include <wlr/types/wlr_fractional_scale_v1.h>
#include <wlr/types/wlr_linux_dmabuf_v1.h>
#include <wlr/types/wlr_linux_drm_syncobj_v1.h>
#include <wlr/types/wlr_presentation_time.h>
#include <wlr/types/wlr_single_pixel_buffer_v1.h>
#include <wlr/types/wlr_subcompositor.h>
#include <wlr/types/wlr_viewporter.h>
#include <wlr/types/wlr_xcursor_manager.h>
#include <wlr/types/wlr_xdg_output_v1.h>
#include <wlr/types/wlr_xdg_toplevel_icon_v1.h>
#ifdef PLYRA_QA
#include <wlr/backend/headless.h>
#endif

static void stop(struct server *s, int code) {
    s->stopping = true;
    s->exit_code = code;
    wl_display_terminate(s->display);
}

void fail(struct server *s, const char *why) {
    if (s->stopping) {
        return;
    }
    wlr_log(WLR_ERROR, "Stopping Plyra: %s", why);
    stop(s, 1);
}

static int supervisor(int signo, void *data) {
    struct server *s = data;
    if (signo != SIGCHLD) {
        stop(s, 0);
        return 0;
    }
    int status;
    pid_t pid;
    while ((pid = waitpid(-1, &status, WNOHANG)) > 0) {
        if (pid == s->shell_pid) {
            s->shell_pid = 0;
            if (!WIFEXITED(status) || WEXITSTATUS(status) != 0 || !s->ready) {
                fail(s, "desktop exited unexpectedly");
            } else {
                stop(s, 0);
            }
        } else if (pid == s->helper_pid) {
            s->helper_pid = 0;
            fail(s, "session policy worker exited");
        }
    }
    return 0;
}

pid_t launch(struct server *s, const char *const args[], bool shell) {
    if (s->stopping) {
        return -1;
    }
    pid_t parent = getpid(), pid = fork();
    if (pid < 0) {
        wlr_log_errno(WLR_ERROR, "fork");
        return -1;
    }
    if (pid) {
        setpgid(pid, pid);
        return pid;
    }
    setpgid(0, 0);
    if (prctl(PR_SET_PDEATHSIG, SIGTERM) < 0 || getppid() != parent) {
        _exit(125);
    }
    sigset_t empty;
    sigemptyset(&empty);
    sigprocmask(SIG_SETMASK, &empty, NULL);
    signal(SIGPIPE, SIG_DFL);
    if (close_range(3, ~0u, CLOSE_RANGE_CLOEXEC) < 0) {
        _exit(125);
    }
    int fd = open("/dev/null", O_RDONLY);
    if (fd >= 0) {
        dup2(fd, STDIN_FILENO);
        if (fd != STDIN_FILENO) {
            close(fd);
        }
    }
    if (shell) {
        char self[32];
        snprintf(self, sizeof(self), "%d", getpid());
        setenv("PLYRA_MOBILE_LOGIN", self, 1);
    }
    execv(args[0], (char *const *)args);
    perror(args[0]);
    _exit(127);
}

static pid_t session_script(struct server *s, const char *name, const char *arg, bool shell) {
    char path[PATH_MAX];
    if (snprintf(path, sizeof(path), "%s/%s", s->bindir, name) >= (int)sizeof(path)) {
        return -1;
    }
    return launch(s, (const char *[]){path, arg, NULL}, shell);
}
void start_action(struct server *s, const char *action) {
    if (!s->testing && (!s->secured || !strcmp(action, "lock"))) {
        session_script(s, "action", action, false);
    }
}

static int timeout(void *data) {
    struct server *s = data;
    if (!s->ready) {
        fail(s, "desktop did not map on every connector in time");
    }
    return 0;
}

void shell_ready(struct server *s) {
    if (s->ready || s->stopping || !s->shell_pid || wl_list_empty(&s->outputs)) {
        return;
    }
    struct output *o;
    each(o, &s->outputs) {
        bool found = false;
        struct view *v;
        each(v, &s->views) if (v->shell && v->mapped && v->output == o) found = true;
        if (!found) {
            return;
        }
    }
    if (s->startup_timer) {
        wl_event_source_remove(s->startup_timer);
        s->startup_timer = NULL;
    }
    s->ready = true;
    focus_output(s, s->primary, true);
    pointer_motion(s, 0);
    wlr_log(WLR_INFO, "PLYRA_DESKTOP_READY outputs=%d primary=%s", wl_list_length(&s->outputs),
            s->primary->wlr->name);
}

static void lost(struct wl_listener *listener, void *data) {
    FROM(server, s, renderer_lost);
    fail(s, "render device lost");
}

static void destroyed(struct wl_listener *listener, void *data) {
    FROM(server, s, backend_lost);
    DROP(s, new_input);
    DROP(s, new_output);
    DROP(s, backend_lost);
    s->backend = NULL;
    fail(s, "backend disconnected");
}

struct devices {
    unsigned drm, input, other;
};
static void identify(struct wlr_backend *b, void *data) {
    struct devices *d = data;
    if (wlr_backend_is_drm(b)) {
        d->drm++;
    } else if (wlr_backend_is_libinput(b)) {
        d->input++;
    } else {
        d->other++;
    }
}

// A secondary device may be unable to import buffers from the main GPU.
// On that specific startup failure, retry once with CPU-readable per-card
// swapchains. No host compositor, no cross-device DMA-BUF, no settings write.
static bool local_devices(struct server *s) {
    s->session = wlr_session_create(s->loop);
    if (!s->session) {
        return false;
    }
    for (int i = 0; i < 60 && !s->session->active && !s->stopping; i++) {
        if (wl_event_loop_dispatch(s->loop, 100) < 0) {
            return false;
        }
    }
    if (!s->session->active || s->stopping) {
        return false;
    }
    s->backend = wlr_multi_backend_create(s->loop);
    if (!s->backend) {
        return false;
    }
    struct wlr_device *devices[16];
    ssize_t count = wlr_session_find_gpus(s->session, 16, devices);
    if (count < 1) {
        return false;
    }
    for (ssize_t i = 0; i < count; i++) {
        struct wlr_backend *card = wlr_drm_backend_create(s->session, devices[i], NULL);
        if (!card) {
            wlr_session_close_file(s->session, devices[i]);
            continue;
        }
        if (!wlr_multi_backend_add(s->backend, card)) {
            wlr_backend_destroy(card);
        }
    }
    struct wlr_backend *input = wlr_libinput_backend_create(s->session);
    if (!input || !wlr_multi_backend_add(s->backend, input)) {
        return false;
    }
    setenv("PLYRA_LOCAL_SCANOUT", "1", 1);
    setenv("WLR_RENDERER", "pixman", 1);
    return true;
}

static bool native(struct server *s) {
    setenv("WLR_BACKENDS", "drm,libinput", 1);
    if (s->local_scanout) {
        if (!local_devices(s)) {
            return false;
        }
    } else {
        s->backend = wlr_backend_autocreate(s->loop, &s->session);
    }
    if (!s->backend || !s->session || !wlr_backend_is_multi(s->backend)) {
        return false;
    }
    struct devices d = {0};
    wlr_multi_for_each_backend(s->backend, identify, &d);
    wlr_log(WLR_INFO, "PLYRA_NATIVE seat=%s drm=%u libinput=%u other=%u", s->session->seat, d.drm, d.input,
            d.other);
    return d.drm && d.input && !d.other;
}

static bool init_display(struct server *s) {
    s->renderer = wlr_renderer_autocreate(s->backend);
    if (!s->renderer || !wlr_renderer_init_wl_shm(s->renderer, s->display)) {
        return false;
    }
    WATCH(s, renderer_lost, s->renderer->events.lost, lost);
    s->allocator = wlr_allocator_autocreate(s->backend, s->renderer);
    if (!s->allocator) {
        return false;
    }
    wlr_compositor_create(s->display, 6, s->renderer);
    wlr_subcompositor_create(s->display);
    wlr_viewporter_create(s->display);
    wlr_presentation_create(s->display, s->backend, 2);
    wlr_single_pixel_buffer_manager_v1_create(s->display);
    wlr_fractional_scale_manager_v1_create(s->display, 1);
    wlr_alpha_modifier_v1_create(s->display);
    s->layout = wlr_output_layout_create(s->display);
    wlr_xdg_output_manager_v1_create(s->display, s->layout);
    wlr_xdg_toplevel_icon_manager_v1_create(s->display, 1);
    s->scene = wlr_scene_create();
    if (!s->scene || !s->layout) {
        return false;
    }
    s->scene_layout = wlr_scene_attach_output_layout(s->scene, s->layout);
    s->desktops = wlr_scene_tree_create(&s->scene->tree);
    s->apps = wlr_scene_tree_create(&s->scene->tree);
    s->shields = wlr_scene_tree_create(&s->scene->tree);
    s->locks = wlr_scene_tree_create(&s->scene->tree);
    if (!s->scene_layout || !s->desktops || !s->apps || !s->shields || !s->locks) {
        return false;
    }
    int drm_fd = wlr_renderer_get_drm_fd(s->renderer);
    const struct wlr_drm_format_set *formats =
        wlr_renderer_get_texture_formats(s->renderer, WLR_BUFFER_CAP_DMABUF);
    if (drm_fd >= 0 && formats && formats->len) {
        struct wlr_linux_dmabuf_v1 *dma =
            wlr_linux_dmabuf_v1_create_with_renderer(s->display, 5, s->renderer);
        if (!dma) {
            return false;
        }
        wlr_scene_set_linux_dmabuf_v1(s->scene, dma);
        if (s->renderer->features.timeline && s->backend->features.timeline) {
            wlr_linux_drm_syncobj_manager_v1_create(s->display, 1, drm_fd);
        }
    }
    if (!fifo_init(s) || !input_init(s)) {
        return false;
    }
    outputs_init(s);
    windows_init(s);
    lock_init(s);
    WATCH(s, backend_lost, s->backend->events.destroy, destroyed);
    return true;
}

static void retire(pid_t pid) {
    if (pid <= 0) {
        return;
    }
    kill(pid, SIGTERM);
    for (int n = 0; n < 80; n++) {
        if (waitpid(pid, NULL, WNOHANG) != 0) {
            return;
        }
        usleep(25000);
    }
    kill(pid, SIGKILL);
    waitpid(pid, NULL, 0);
}

static bool start(struct server *s, const char *sizes) {
    if (!control_init(s)) {
        return false;
    }
    s->wayland = wl_display_add_socket_auto(s->display);
    if (!s->wayland || setenv("WAYLAND_DISPLAY", s->wayland, 1) < 0) {
        return false;
    }
    if (!wlr_backend_start(s->backend)) {
        return false;
    }
#ifdef PLYRA_QA
    if (s->testing && !test_init(s, sizes)) {
        return false;
    }
#endif
    if (!s->testing && !s->local_scanout && !s->stopping && (s->degraded || !s->primary)) {
        wlr_log(WLR_ERROR, "Direct scanout failed at startup. Requesting local buffers.");
        stop(s, 75);
        return false;
    }
    if (s->stopping || !s->primary) {
        return false;
    }
    struct wlr_box b = s->primary->box;
    wlr_cursor_warp_closest(s->cursor, NULL, b.x + b.width * .5, b.y + b.height * .5);
    wlr_cursor_set_xcursor(s->cursor, s->xcursor, "default");
    publish(s);
    wl_event_loop_dispatch_idle(s->loop);
    if (!s->testing) {
        s->helper_pid = session_script(s, "runner", "monitor", false);
        if (s->helper_pid <= 0) {
            return false;
        }
    }
    s->shell_pid = session_script(s, "runner", "shell", true);
    if (s->shell_pid <= 0) {
        return false;
    }
    publish(s);
    wl_event_loop_dispatch_idle(s->loop);
    wlr_log(WLR_INFO, "PLYRA_DISPLAY socket=%s backend=%s", s->wayland, s->testing ? "headless" : "drm");
    s->startup_timer = wl_event_loop_add_timer(s->loop, timeout, s);
    return s->startup_timer && !wl_event_source_timer_update(s->startup_timer, 30000);
}

int main(int argc, char **argv) {
    if (argc >= 2 && !strcmp(argv[1], "--ctl")) {
        return control_client(argc, argv);
    }
    if (!getuid() || getuid() != geteuid() || getgid() != getegid()) {
        return 2;
    }
    struct server srv = {.control_fd = -1};
    struct server *s = &srv;
    const char *sizes = NULL;
#ifdef PLYRA_QA
    if (argc == 3 && !strcmp(argv[1], "--headless")) {
        s->testing = true;
        sizes = argv[2];
    }
#endif
    s->local_scanout = argc == 2 && !strcmp(argv[1], "--local-scanout");
    if (!s->testing && !s->local_scanout && (argc != 2 || strcmp(argv[1], "--session"))) {
        fputs("Usage: plyra-display --session | --ctl ACTION [TARGET]\n", stderr);
        return 2;
    }
    umask(0077);
    unsetenv("DISPLAY");
    unsetenv("WAYLAND_DISPLAY");
    unsetenv("WAYLAND_SOCKET");
    unsetenv("PLYRA_MOBILE_LOGIN");
    unsetenv("PLYRA_TEST_DISPLAY");
    unsetenv("PLYRA_LOCAL_SCANOUT");
    ssize_t len = readlink("/proc/self/exe", s->bindir, sizeof(s->bindir) - 1);
    if (len < 1 || len >= (ssize_t)sizeof(s->bindir) - 1 || !strrchr(s->bindir, '/')) {
        return 2;
    }
    *strrchr(s->bindir, '/') = 0;
    wl_list_init(&s->views);
    wl_list_init(&s->outputs);
    wl_list_init(&s->lock_views);
    wlr_log_init(WLR_INFO, NULL);
    s->display = wl_display_create();
    if (!s->display) {
        return 1;
    }
    s->loop = wl_display_get_event_loop(s->display);
    signal(SIGPIPE, SIG_IGN);
    int signals[] = {SIGCHLD, SIGINT, SIGHUP, SIGTERM};
    for (unsigned i = 0; i < sizeof(signals) / sizeof(*signals); i++) {
        if (!wl_event_loop_add_signal(s->loop, signals[i], supervisor, s)) {
            return 1;
        }
    }
#ifdef PLYRA_QA
    if (s->testing) {
        setenv("WLR_RENDERER", "pixman", 1);
        setenv("PLYRA_TEST_DISPLAY", "1", 1);
        s->backend = wlr_headless_backend_create(s->loop);
        if (!s->backend) {
            return 1;
        }
    } else
#endif
        if (!native(s)) {
        fputs("Plyra needs an active local seat, a DRM device and libinput.\n", stderr);
        wl_display_destroy(s->display);
        return 1;
    }
    if (!init_display(s)) {
        fputs("Plyra could not initialize rendering or input.\n", stderr);
        wl_display_destroy(s->display);
        if (!s->testing && !s->local_scanout) {
            execl("/proc/self/exe", "plyra-display", "--local-scanout", (char *)NULL);
        }
        return 1;
    }
    if (!start(s, sizes)) {
        fail(s, "no usable output or session startup failure");
    }
    if (!s->stopping) {
        wl_display_run(s->display);
    }
    s->stopping = true;
    retire(s->helper_pid);
    retire(s->shell_pid);
    wl_display_destroy_clients(s->display);
#ifdef PLYRA_QA
    if (s->testing) {
        test_finish(s);
    }
#endif
    if (s->startup_timer) {
        wl_event_source_remove(s->startup_timer);
    }
    control_close(s);
    if (s->backend) {
        wlr_backend_destroy(s->backend);
    }
    DROP(s, new_top);
    DROP(s, new_popup);
    DROP(s, new_decoration);
    DROP(s, activate);
    DROP(s, new_lock);
    DROP(s, renderer_lost);
    input_finish(s);
    wlr_scene_node_destroy(&s->scene->tree.node);
    wlr_output_layout_destroy(s->layout);
    wl_display_destroy(s->display);
    wlr_allocator_destroy(s->allocator);
    wlr_renderer_destroy(s->renderer);
    if (s->exit_code == 75 && !s->testing && !s->local_scanout) {
        execl("/proc/self/exe", "plyra-display", "--local-scanout", (char *)NULL);
        perror("local scanout");
        return 1;
    }
    return s->exit_code;
}

// FVPROV1 14946 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkZjAwODhjZmU3NGZkMmNlYzdlYTBlNmQ1MjkxYzU5Y2U0YjRlM2NhNDgxNjQ3YzRkYzQxYWY2NzU1NWI4ZWE2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Rvb2xzL21vYmlsZS9kaXJlY3QvbWFpbi5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMWMyYTE0YzhiNjg2NTQ2ZDdjYjIwNDMwZDc3YmVhNjk2ODNhZWRkMzJhOTNhZDg3ZTEwNjc4Y2Y3M2VkMjgzYzE3OWUxNjdiNWNkMmMwMTZhZTAxOTFjNmE1ZmM3MTM2ODU0ZDgxZmRhYzMxYWFjN2NhZGZlZDA5NDUzOWU1MGYifV19XQ== FVPROV1-END
