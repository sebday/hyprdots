/*
 * evo-lock C shim: Wayland ext-session-lock-v1 + wl_shm + Cairo + xkbcommon + libpam.
 * Locks all connected (and hotplugged) outputs simultaneously, authenticates via PAM
 * on a worker thread so rendering never stalls, explicit_bzero's all secret bytes
 * immediately after verification, and unlocks cleanly on PAM_SUCCESS.
 */
#define _GNU_SOURCE
#include <cairo/cairo.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <pwd.h>
#include <security/pam_appl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "ext-session-lock-v1-client-protocol.h"

#define MAX_OUTPUTS 16
#define MAX_PW_LEN 256

typedef struct {
    uint32_t bg;
    uint32_t fg;
    uint32_t accent;
    uint32_t error;
    uint32_t muted;
    float radius;
} LockPalette;

typedef struct LockApp LockApp;

typedef struct {
    LockApp *app;
    uint32_t reg_name;
    struct wl_output *wl_out;
    struct wl_surface *surface;
    struct ext_session_lock_surface_v1 *lock_surface;
    uint32_t width;
    uint32_t height;
    int32_t scale;
    bool in_use;
    bool configured;
    bool dirty;
} LockOutput;

struct LockApp {
    struct wl_display *dpy;
    struct wl_registry *reg;
    struct wl_compositor *compositor;
    struct wl_shm *shm;
    struct wl_seat *seat;
    struct wl_keyboard *keyboard;
    struct ext_session_lock_manager_v1 *lock_mgr;
    struct ext_session_lock_v1 *lock;

    struct xkb_context *xkb_ctx;
    struct xkb_keymap *xkb_keymap;
    struct xkb_state *xkb_state;

    LockOutput outputs[MAX_OUTPUTS];

    LockPalette pal;
    uint8_t *bg_bgra;
    cairo_surface_t *bg_surf;
    uint32_t bg_w;
    uint32_t bg_h;

    char user[128];
    char pam_dir[512];

    char password[MAX_PW_LEN];
    size_t pw_len;
    char error_msg[128];
    bool locked_ack;
    bool finished;
    bool unlocked;

    /* PAM worker thread + wakeup pipe */
    int wake_pipe[2];
    pthread_mutex_t mu;
    pthread_t auth_thread;
    bool auth_thread_valid;
    bool auth_running;
    int auth_result; /* 0 = pending, 1 = ok, -1 = failed */
};

/* ---- Helpers ---- */

static double ch_r(uint32_t rgb) { return ((rgb >> 16) & 0xFF) / 255.0; }
static double ch_g(uint32_t rgb) { return ((rgb >> 8) & 0xFF) / 255.0; }
static double ch_b(uint32_t rgb) { return (rgb & 0xFF) / 255.0; }

static int create_shm_file(size_t size) {
    int fd = memfd_create("evo-lock-shm", MFD_CLOEXEC);
    if (fd < 0) return -1;
    if (ftruncate(fd, (off_t)size) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

static void rounded_rect(cairo_t *cr, double x, double y, double w, double h, double r) {
    if (r < 0.0) r = 0.0;
    if (r > h * 0.5) r = h * 0.5;
    if (r > w * 0.5) r = w * 0.5;
    double deg = M_PI / 180.0;
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + w - r, y + r, r, -90 * deg, 0 * deg);
    cairo_arc(cr, x + w - r, y + h - r, r, 0 * deg, 90 * deg);
    cairo_arc(cr, x + r, y + h - r, r, 90 * deg, 180 * deg);
    cairo_arc(cr, x + r, y + r, r, 180 * deg, 270 * deg);
    cairo_close_path(cr);
}

/* ---- PAM Authentication ---- */

typedef struct {
    char pw[MAX_PW_LEN];
} PamConvData;

static int pam_conv_cb(int num_msg, const struct pam_message **msg,
                       struct pam_response **resp, void *appdata_ptr) {
    PamConvData *d = (PamConvData *)appdata_ptr;
    if (num_msg <= 0 || !d) return PAM_CONV_ERR;
    struct pam_response *r = calloc((size_t)num_msg, sizeof(struct pam_response));
    if (!r) return PAM_BUF_ERR;
    for (int i = 0; i < num_msg; i++) {
        if (msg[i]->msg_style == PAM_PROMPT_ECHO_OFF || msg[i]->msg_style == PAM_PROMPT_ECHO_ON) {
            r[i].resp = strdup(d->pw);
            if (!r[i].resp) {
                for (int j = 0; j < i; j++) {
                    if (r[j].resp) {
                        explicit_bzero(r[j].resp, strlen(r[j].resp));
                        free(r[j].resp);
                    }
                }
                free(r);
                return PAM_BUF_ERR;
            }
            r[i].resp_retcode = 0;
        }
    }
    *resp = r;
    return PAM_SUCCESS;
}

static bool verify_pam_password(const char *user, const char *pam_dir, const char *pw) {
    PamConvData conv_data;
    memset(&conv_data, 0, sizeof(conv_data));
    snprintf(conv_data.pw, sizeof(conv_data.pw), "%s", pw ? pw : "");

    struct pam_conv conv = { .conv = pam_conv_cb, .appdata_ptr = &conv_data };
    pam_handle_t *pamh = NULL;
    int rc = PAM_AUTH_ERR;

    if (pam_dir && pam_dir[0]) {
        rc = pam_start_confdir("evo-lock-password", user, &conv, pam_dir, &pamh);
    }
    if (rc != PAM_SUCCESS || !pamh) {
        if (pamh) { pam_end(pamh, rc); pamh = NULL; }
        rc = pam_start("login", user, &conv, &pamh);
    }
    bool ok = false;
    if (rc == PAM_SUCCESS && pamh) {
        rc = pam_authenticate(pamh, PAM_SILENT);
        if (rc == PAM_SUCCESS) {
            int acct = pam_acct_mgmt(pamh, PAM_SILENT);
            ok = (acct == PAM_SUCCESS || acct == PAM_NEW_AUTHTOK_REQD);
        }
        pam_end(pamh, rc);
    }
    explicit_bzero(&conv_data, sizeof(conv_data));
    return ok;
}

typedef struct {
    LockApp *app;
    char pw[MAX_PW_LEN];
} AuthThreadArg;

static void *auth_worker(void *arg) {
    AuthThreadArg *ta = (AuthThreadArg *)arg;
    LockApp *app = ta->app;
    bool ok = verify_pam_password(app->user, app->pam_dir, ta->pw);
    explicit_bzero(ta->pw, sizeof(ta->pw));
    free(ta);

    pthread_mutex_lock(&app->mu);
    app->auth_running = false;
    app->auth_result = ok ? 1 : -1;
    pthread_mutex_unlock(&app->mu);

    uint8_t b = 1;
    (void)write(app->wake_pipe[1], &b, 1);
    return NULL;
}

static void start_auth(LockApp *app) {
    pthread_mutex_lock(&app->mu);
    if (app->auth_running || app->pw_len == 0) {
        pthread_mutex_unlock(&app->mu);
        return;
    }
    pthread_mutex_unlock(&app->mu);

    if (app->auth_thread_valid) {
        pthread_join(app->auth_thread, NULL);
        app->auth_thread_valid = false;
    }

    pthread_mutex_lock(&app->mu);
    if (app->auth_running || app->pw_len == 0) {
        pthread_mutex_unlock(&app->mu);
        return;
    }
    AuthThreadArg *ta = calloc(1, sizeof(AuthThreadArg));
    if (!ta) {
        pthread_mutex_unlock(&app->mu);
        return;
    }
    ta->app = app;
    memcpy(ta->pw, app->password, app->pw_len);
    ta->pw[app->pw_len] = '\0';

    explicit_bzero(app->password, sizeof(app->password));
    app->pw_len = 0;
    app->error_msg[0] = '\0';
    app->auth_running = true;
    app->auth_result = 0;
    pthread_mutex_unlock(&app->mu);

    if (pthread_create(&app->auth_thread, NULL, auth_worker, ta) == 0) {
        app->auth_thread_valid = true;
    } else {
        explicit_bzero(ta->pw, sizeof(ta->pw));
        free(ta);
        pthread_mutex_lock(&app->mu);
        app->auth_running = false;
        app->auth_result = -1;
        pthread_mutex_unlock(&app->mu);
    }
}

/* ---- Rendering ---- */

static size_t count_utf8_codepoints(const char *s, size_t len) {
    size_t n = 0;
    for (size_t i = 0; i < len; i++) {
        if ((((unsigned char)s[i]) & 0xC0) != 0x80) n++;
    }
    return n;
}

static void mark_all_dirty(LockApp *app) {
    for (int i = 0; i < MAX_OUTPUTS; i++) {
        if (app->outputs[i].in_use) {
            app->outputs[i].dirty = true;
        }
    }
}

static void render_output(LockOutput *out) {
    LockApp *app = out->app;
    if (!out->in_use || !out->configured || out->width == 0 || out->height == 0 || !app->shm) return;
    out->dirty = false;

    int32_t scale = out->scale > 0 ? out->scale : 1;
    if (scale > 8) scale = 8;
    bool can_scale = wl_proxy_get_version((struct wl_proxy *)out->surface) >= WL_SURFACE_SET_BUFFER_SCALE_SINCE_VERSION;
    if (!can_scale) scale = 1;

    uint32_t w = out->width;
    uint32_t h = out->height;
    uint32_t buf_w = w * (uint32_t)scale;
    uint32_t buf_h = h * (uint32_t)scale;
    uint32_t stride = buf_w * 4;
    size_t size = (size_t)stride * (size_t)buf_h;

    int fd = create_shm_file(size);
    if (fd < 0) return;
    uint8_t *data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        close(fd);
        return;
    }

    cairo_surface_t *surf = cairo_image_surface_create_for_data(data, CAIRO_FORMAT_ARGB32, (int)buf_w, (int)buf_h, (int)stride);
    cairo_t *cr = cairo_create(surf);
    if (scale > 1) {
        cairo_scale(cr, (double)scale, (double)scale);
    }

    /* 1. Solid theme backdrop */
    cairo_set_source_rgb(cr, ch_r(app->pal.bg), ch_g(app->pal.bg), ch_b(app->pal.bg));
    cairo_paint(cr);

    /* 2. Pre-decoded, blurred, and pre-converted BGRA wallpaper (cover-fit) */
    if (app->bg_surf && app->bg_w > 0 && app->bg_h > 0) {
        double sx = (double)w / (double)app->bg_w;
        double sy = (double)h / (double)app->bg_h;
        double sc = sx > sy ? sx : sy;
        double dw = (double)app->bg_w * sc;
        double dh = (double)app->bg_h * sc;
        double ox = ((double)w - dw) * 0.5;
        double oy = ((double)h - dh) * 0.5;
        cairo_save(cr);
        cairo_translate(cr, ox, oy);
        cairo_scale(cr, sc, sc);
        cairo_set_source_surface(cr, app->bg_surf, 0, 0);
        cairo_paint(cr);
        cairo_restore(cr);

        /* Subtle dark tint for crisp input legibility */
        cairo_set_source_rgba(cr, ch_r(app->pal.bg), ch_g(app->pal.bg), ch_b(app->pal.bg), 0.24);
        cairo_paint(cr);
    }

    /* 3. Centered LockView input field (381x67, 3px border) */
    double fw = 381.0;
    double fh = 67.0;
    double fx = ((double)w - fw) * 0.5;
    double fy = ((double)h - fh) * 0.5;
    double rad = (double)app->pal.radius;

    pthread_mutex_lock(&app->mu);
    bool checking = app->auth_running;
    size_t dots = count_utf8_codepoints(app->password, app->pw_len);
    char err_copy[128];
    snprintf(err_copy, sizeof(err_copy), "%s", app->error_msg);
    pthread_mutex_unlock(&app->mu);

    bool has_err = (err_copy[0] != '\0');
    uint32_t border_rgb = has_err ? app->pal.error : app->pal.accent;

    rounded_rect(cr, fx, fy, fw, fh, rad);
    cairo_set_source_rgba(cr, ch_r(app->pal.bg), ch_g(app->pal.bg), ch_b(app->pal.bg), 0.94);
    cairo_fill_preserve(cr);
    cairo_set_source_rgb(cr, ch_r(border_rgb), ch_g(border_rgb), ch_b(border_rgb));
    cairo_set_line_width(cr, 3.0);
    cairo_stroke(cr);

    if (dots > 0) {
        /* Draw centered password dots, auto-scaling when long */
        double dot_r = 7.0;
        double gap = 10.0;
        double total_w = (double)dots * (dot_r * 2.0) + (double)(dots - 1) * gap;
        double avail = fw - 44.0;
        if (total_w > avail && total_w > 0.0) {
            double k = avail / total_w;
            dot_r *= k;
            gap *= k;
            if (dot_r < 2.2) dot_r = 2.2;
            total_w = (double)dots * (dot_r * 2.0) + (double)(dots - 1) * gap;
        }
        double start_x = fx + (fw - total_w) * 0.5 + dot_r;
        double cy = fy + fh * 0.5;
        cairo_set_source_rgb(cr, ch_r(app->pal.fg), ch_g(app->pal.fg), ch_b(app->pal.fg));
        for (size_t i = 0; i < dots; i++) {
            double cx = start_x + (double)i * (dot_r * 2.0 + gap);
            cairo_new_sub_path(cr);
            cairo_arc(cr, cx, cy, dot_r, 0, 2.0 * M_PI);
            cairo_fill(cr);
        }
    } else {
        const char *label = checking ? "Checking..." : (has_err ? err_copy : "Enter Password");
        uint32_t txt_rgb = checking ? app->pal.fg : (has_err ? app->pal.error : app->pal.muted);
        cairo_select_font_face(cr, "CaskaydiaMono Nerd Font",
            has_err ? CAIRO_FONT_SLANT_ITALIC : CAIRO_FONT_SLANT_NORMAL,
            CAIRO_FONT_WEIGHT_BOLD);
        cairo_set_font_size(cr, 18.0);
        cairo_text_extents_t ext;
        cairo_text_extents(cr, label, &ext);
        double tx = fx + (fw - ext.width) * 0.5 - ext.x_bearing;
        double ty = fy + (fh - ext.height) * 0.5 - ext.y_bearing;
        cairo_set_source_rgb(cr, ch_r(txt_rgb), ch_g(txt_rgb), ch_b(txt_rgb));
        cairo_move_to(cr, tx, ty);
        cairo_show_text(cr, label);
    }

    cairo_destroy(cr);
    cairo_surface_destroy(surf);

    struct wl_shm_pool *pool = wl_shm_create_pool(app->shm, fd, (int32_t)size);
    struct wl_buffer *buf = wl_shm_pool_create_buffer(pool, 0, (int32_t)buf_w, (int32_t)buf_h, (int32_t)stride, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    munmap(data, size);
    close(fd);

    if (can_scale) {
        wl_surface_set_buffer_scale(out->surface, scale);
    }
    wl_surface_attach(out->surface, buf, 0, 0);
    wl_surface_damage_buffer(out->surface, 0, 0, (int32_t)buf_w, (int32_t)buf_h);
    wl_surface_commit(out->surface);
    wl_buffer_destroy(buf);
}

/* ---- Wayland Listeners ---- */

static void on_out_geometry(void *d, struct wl_output *o, int32_t x, int32_t y,
    int32_t pw, int32_t ph, int32_t sub, const char *make, const char *model, int32_t tr) {
    (void)d; (void)o; (void)x; (void)y; (void)pw; (void)ph; (void)sub; (void)make; (void)model; (void)tr;
}
static void on_out_mode(void *d, struct wl_output *o, uint32_t flags, int32_t w, int32_t h, int32_t r) {
    (void)d; (void)o; (void)flags; (void)w; (void)h; (void)r;
}
static void on_out_done(void *d, struct wl_output *o) { (void)d; (void)o; }
static void on_out_scale(void *d, struct wl_output *o, int32_t factor) {
    (void)o;
    LockOutput *out = (LockOutput *)d;
    if (!out || !out->in_use) return;
    int32_t s = factor > 0 ? factor : 1;
    if (s > 8) s = 8;
    if (out->scale != s) {
        out->scale = s;
        out->dirty = true;
    }
}
static void on_out_name(void *d, struct wl_output *o, const char *name) { (void)d; (void)o; (void)name; }
static void on_out_description(void *d, struct wl_output *o, const char *desc) { (void)d; (void)o; (void)desc; }

static const struct wl_output_listener g_out_listener = {
    .geometry = on_out_geometry,
    .mode = on_out_mode,
    .done = on_out_done,
    .scale = on_out_scale,
    .name = on_out_name,
    .description = on_out_description,
};

static void on_lock_surface_configure(void *data, struct ext_session_lock_surface_v1 *ls,
                                      uint32_t serial, uint32_t width, uint32_t height) {
    LockOutput *out = (LockOutput *)data;
    ext_session_lock_surface_v1_ack_configure(ls, serial);
    out->width = width;
    out->height = height;
    out->configured = true;
    out->dirty = true;
    render_output(out);
}

static const struct ext_session_lock_surface_v1_listener g_lock_surface_listener = {
    .configure = on_lock_surface_configure,
};

static void create_lock_surface_for(LockApp *app, LockOutput *out) {
    if (!app->lock || !app->compositor || !out->wl_out || out->lock_surface) return;
    out->surface = wl_compositor_create_surface(app->compositor);
    out->lock_surface = ext_session_lock_v1_get_lock_surface(app->lock, out->surface, out->wl_out);
    ext_session_lock_surface_v1_add_listener(out->lock_surface, &g_lock_surface_listener, out);
}

static void on_lock_locked(void *data, struct ext_session_lock_v1 *lock) {
    (void)lock;
    LockApp *app = (LockApp *)data;
    app->locked_ack = true;
    mark_all_dirty(app);
}

static void on_lock_finished(void *data, struct ext_session_lock_v1 *lock) {
    (void)lock;
    LockApp *app = (LockApp *)data;
    app->finished = true;
}

static const struct ext_session_lock_v1_listener g_lock_listener = {
    .locked = on_lock_locked,
    .finished = on_lock_finished,
};

/* ---- Keyboard Input (xkbcommon) ---- */

static void on_kbd_keymap(void *data, struct wl_keyboard *kbd, uint32_t format, int32_t fd, uint32_t size) {
    (void)kbd;
    LockApp *app = (LockApp *)data;
    if (format != WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1) {
        close(fd);
        return;
    }
    char *map = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (map == MAP_FAILED) return;

    struct xkb_keymap *km = xkb_keymap_new_from_string(app->xkb_ctx, map, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
    munmap(map, size);
    if (!km) return;

    struct xkb_state *st = xkb_state_new(km);
    if (!st) {
        xkb_keymap_unref(km);
        return;
    }
    if (app->xkb_state) xkb_state_unref(app->xkb_state);
    if (app->xkb_keymap) xkb_keymap_unref(app->xkb_keymap);
    app->xkb_keymap = km;
    app->xkb_state = st;
}

static void on_kbd_enter(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf, struct wl_array *keys) {
    (void)d; (void)k; (void)s; (void)sf; (void)keys;
}
static void on_kbd_leave(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf) {
    (void)d; (void)k; (void)s; (void)sf;
}
static void on_kbd_repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) {
    (void)d; (void)k; (void)rate; (void)delay;
}

static void on_kbd_modifiers(void *data, struct wl_keyboard *kbd, uint32_t serial,
                             uint32_t mods_depressed, uint32_t mods_latched, uint32_t mods_locked, uint32_t group) {
    (void)kbd; (void)serial;
    LockApp *app = (LockApp *)data;
    if (app->xkb_state) {
        xkb_state_update_mask(app->xkb_state, mods_depressed, mods_latched, mods_locked, 0, 0, group);
    }
}

static void on_kbd_key(void *data, struct wl_keyboard *kbd, uint32_t serial, uint32_t time, uint32_t key, uint32_t state) {
    (void)kbd; (void)serial; (void)time;
    LockApp *app = (LockApp *)data;
    if (state != WL_KEYBOARD_KEY_STATE_PRESSED || !app->xkb_state) return;

    pthread_mutex_lock(&app->mu);
    bool busy = app->auth_running;
    pthread_mutex_unlock(&app->mu);
    if (busy) return;

    xkb_keycode_t kc = key + 8;
    xkb_keysym_t sym = xkb_state_key_get_one_sym(app->xkb_state, kc);
    bool ctrl = xkb_state_mod_name_is_active(app->xkb_state, XKB_MOD_NAME_CTRL, XKB_STATE_MODS_EFFECTIVE) > 0;

    if (sym == XKB_KEY_Return || sym == XKB_KEY_KP_Enter) {
        start_auth(app);
        mark_all_dirty(app);
        return;
    }
    if (sym == XKB_KEY_Escape || (ctrl && (sym == XKB_KEY_u || sym == XKB_KEY_U))) {
        explicit_bzero(app->password, sizeof(app->password));
        app->pw_len = 0;
        app->error_msg[0] = '\0';
        mark_all_dirty(app);
        return;
    }
    if (sym == XKB_KEY_BackSpace) {
        if (app->pw_len > 0) {
            size_t cut = app->pw_len - 1;
            while (cut > 0 && (((unsigned char)app->password[cut]) & 0xC0) == 0x80) cut--;
            explicit_bzero(app->password + cut, app->pw_len - cut);
            app->pw_len = cut;
            app->error_msg[0] = '\0';
            mark_all_dirty(app);
        }
        return;
    }
    if (ctrl) return;

    char utf8[32];
    int n = xkb_state_key_get_utf8(app->xkb_state, kc, utf8, sizeof(utf8));
    if (n > 0 && (unsigned char)utf8[0] >= 0x20) {
        if (app->pw_len + (size_t)n < MAX_PW_LEN - 1) {
            memcpy(app->password + app->pw_len, utf8, (size_t)n);
            app->pw_len += (size_t)n;
            app->password[app->pw_len] = '\0';
            app->error_msg[0] = '\0';
            mark_all_dirty(app);
        }
    }
    explicit_bzero(utf8, sizeof(utf8));
}

static const struct wl_keyboard_listener g_kbd_listener = {
    .keymap = on_kbd_keymap,
    .enter = on_kbd_enter,
    .leave = on_kbd_leave,
    .key = on_kbd_key,
    .modifiers = on_kbd_modifiers,
    .repeat_info = on_kbd_repeat,
};

static void on_seat_caps(void *data, struct wl_seat *seat, uint32_t caps) {
    LockApp *app = (LockApp *)data;
    if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !app->keyboard) {
        app->keyboard = wl_seat_get_keyboard(seat);
        wl_keyboard_add_listener(app->keyboard, &g_kbd_listener, app);
    } else if (!(caps & WL_SEAT_CAPABILITY_KEYBOARD) && app->keyboard) {
        wl_keyboard_destroy(app->keyboard);
        app->keyboard = NULL;
    }
}
static void on_seat_name(void *d, struct wl_seat *s, const char *n) { (void)d; (void)s; (void)n; }

static const struct wl_seat_listener g_seat_listener = {
    .capabilities = on_seat_caps,
    .name = on_seat_name,
};

static void on_reg_global(void *data, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t ver) {
    LockApp *app = (LockApp *)data;
    if (strcmp(iface, wl_compositor_interface.name) == 0) {
        app->compositor = wl_registry_bind(reg, name, &wl_compositor_interface, ver >= 4 ? 4 : ver);
    } else if (strcmp(iface, wl_shm_interface.name) == 0) {
        app->shm = wl_registry_bind(reg, name, &wl_shm_interface, 1);
    } else if (strcmp(iface, wl_seat_interface.name) == 0 && !app->seat) {
        app->seat = wl_registry_bind(reg, name, &wl_seat_interface, ver >= 5 ? 5 : ver);
        wl_seat_add_listener(app->seat, &g_seat_listener, app);
    } else if (strcmp(iface, ext_session_lock_manager_v1_interface.name) == 0) {
        app->lock_mgr = wl_registry_bind(reg, name, &ext_session_lock_manager_v1_interface, 1);
    } else if (strcmp(iface, wl_output_interface.name) == 0) {
        LockOutput *o = NULL;
        for (int i = 0; i < MAX_OUTPUTS; i++) {
            if (!app->outputs[i].in_use) {
                o = &app->outputs[i];
                break;
            }
        }
        if (!o) return;
        memset(o, 0, sizeof(*o));
        o->app = app;
        o->reg_name = name;
        o->scale = 1;
        o->in_use = true;
        o->wl_out = wl_registry_bind(reg, name, &wl_output_interface, ver >= 4 ? 4 : ver);
        if (o->wl_out) {
            wl_output_add_listener(o->wl_out, &g_out_listener, o);
        }
        if (app->lock) {
            create_lock_surface_for(app, o);
        }
    }
}

static void on_reg_remove(void *data, struct wl_registry *reg, uint32_t name) {
    (void)reg;
    LockApp *app = (LockApp *)data;
    for (int i = 0; i < MAX_OUTPUTS; i++) {
        if (app->outputs[i].in_use && app->outputs[i].reg_name == name) {
            if (app->outputs[i].lock_surface) ext_session_lock_surface_v1_destroy(app->outputs[i].lock_surface);
            if (app->outputs[i].surface) wl_surface_destroy(app->outputs[i].surface);
            if (app->outputs[i].wl_out) wl_output_destroy(app->outputs[i].wl_out);
            memset(&app->outputs[i], 0, sizeof(LockOutput));
            break;
        }
    }
}

static const struct wl_registry_listener g_reg_listener = {
    .global = on_reg_global,
    .global_remove = on_reg_remove,
};

/* ---- Exported FFI Symbols ---- */

int32_t evo_lock_pam_ready(const uint8_t *pam_dir, uint64_t pam_dir_len) {
    if (pam_dir && pam_dir_len > 0 && pam_dir_len < 480) {
        char path[512];
        memcpy(path, pam_dir, (size_t)pam_dir_len);
        snprintf(path + pam_dir_len, sizeof(path) - (size_t)pam_dir_len, "/evo-lock-password");
        if (access(path, R_OK) == 0) return 1;
    }
    return access("/etc/pam.d/login", R_OK) == 0 ? 1 : 0;
}

int32_t evo_lock_run(
    const uint8_t *user, uint64_t user_len,
    const uint8_t *pam_dir, uint64_t pam_dir_len,
    uint32_t bg_rgb, uint32_t fg_rgb, uint32_t accent_rgb, uint32_t err_rgb, uint32_t muted_rgb,
    float corner_radius,
    const uint8_t *bg_rgba, uint64_t bg_rgba_len,
    uint32_t bg_w, uint32_t bg_h
) {
    if (!evo_lock_pam_ready(pam_dir, pam_dir_len)) return -2;

    LockApp app;
    memset(&app, 0, sizeof(app));
    struct passwd *pw = getpwuid(geteuid());
    if (pw && pw->pw_name && pw->pw_name[0]) {
        snprintf(app.user, sizeof(app.user), "%s", pw->pw_name);
    } else if (user && user_len > 0 && user_len < 120) {
        memcpy(app.user, user, (size_t)user_len);
        app.user[user_len] = '\0';
    } else {
        return -1;
    }
    if (pam_dir && pam_dir_len > 0 && pam_dir_len < sizeof(app.pam_dir) - 1) {
        memcpy(app.pam_dir, pam_dir, (size_t)pam_dir_len);
        app.pam_dir[pam_dir_len] = '\0';
    }
    app.pal.bg = bg_rgb;
    app.pal.fg = fg_rgb;
    app.pal.accent = accent_rgb;
    app.pal.error = err_rgb;
    app.pal.muted = muted_rgb;
    app.pal.radius = corner_radius;

    if (pipe2(app.wake_pipe, O_NONBLOCK | O_CLOEXEC) < 0) return -3;
    pthread_mutex_init(&app.mu, NULL);
    int32_t ret = 1;

    /* Pre-convert RGBA wallpaper to Cairo BGRA surface once */
    if (bg_rgba && bg_w > 0 && bg_h > 0 && bg_rgba_len >= (uint64_t)bg_w * (uint64_t)bg_h * 4u) {
        size_t npx = (size_t)bg_w * (size_t)bg_h;
        size_t bg_stride = (size_t)bg_w * 4;
        app.bg_bgra = malloc(bg_stride * (size_t)bg_h);
        if (app.bg_bgra) {
            for (size_t p = 0; p < npx; p++) {
                uint8_t r = bg_rgba[p * 4 + 0];
                uint8_t g = bg_rgba[p * 4 + 1];
                uint8_t b = bg_rgba[p * 4 + 2];
                app.bg_bgra[p * 4 + 0] = b;
                app.bg_bgra[p * 4 + 1] = g;
                app.bg_bgra[p * 4 + 2] = r;
                app.bg_bgra[p * 4 + 3] = 255;
            }
            app.bg_surf = cairo_image_surface_create_for_data(
                app.bg_bgra, CAIRO_FORMAT_RGB24, (int)bg_w, (int)bg_h, (int)bg_stride);
            app.bg_w = bg_w;
            app.bg_h = bg_h;
        }
    }

    app.xkb_ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    app.dpy = wl_display_connect(NULL);
    if (!app.dpy || !app.xkb_ctx) {
        ret = -4;
        goto cleanup;
    }

    app.reg = wl_display_get_registry(app.dpy);
    if (!app.reg) {
        ret = -4;
        goto cleanup;
    }
    wl_registry_add_listener(app.reg, &g_reg_listener, &app);
    wl_display_roundtrip(app.dpy);
    wl_display_roundtrip(app.dpy);

    int active_outputs = 0;
    for (int i = 0; i < MAX_OUTPUTS; i++) {
        if (app.outputs[i].in_use) active_outputs++;
    }
    if (!app.lock_mgr || !app.compositor || !app.shm || active_outputs == 0) {
        fprintf(stderr, "evo-lock: missing Wayland lock manager or outputs\n");
        ret = -5;
        goto cleanup;
    }

    app.lock = ext_session_lock_manager_v1_lock(app.lock_mgr);
    ext_session_lock_v1_add_listener(app.lock, &g_lock_listener, &app);
    for (int i = 0; i < MAX_OUTPUTS; i++) {
        if (app.outputs[i].in_use) {
            create_lock_surface_for(&app, &app.outputs[i]);
        }
    }
    wl_display_roundtrip(app.dpy);

    int wl_fd = wl_display_get_fd(app.dpy);
    while (!app.finished && !app.unlocked) {
        /* Drain PAM auth completions */
        uint8_t drain[32];
        while (read(app.wake_pipe[0], drain, sizeof(drain)) > 0) {}

        pthread_mutex_lock(&app.mu);
        int res = app.auth_result;
        if (res != 0) app.auth_result = 0;
        pthread_mutex_unlock(&app.mu);

        if (res != 0 && app.auth_thread_valid) {
            pthread_join(app.auth_thread, NULL);
            app.auth_thread_valid = false;
        }

        if (res == 1) {
            app.unlocked = true;
            ret = 0;
            break;
        } else if (res == -1) {
            snprintf(app.error_msg, sizeof(app.error_msg), "Authentication failed");
            mark_all_dirty(&app);
        }

        for (int i = 0; i < MAX_OUTPUTS; i++) {
            if (app.outputs[i].in_use && app.outputs[i].dirty && app.outputs[i].configured) {
                render_output(&app.outputs[i]);
            }
        }

        while (wl_display_prepare_read(app.dpy) != 0) {
            if (wl_display_dispatch_pending(app.dpy) < 0) goto cleanup;
        }
        if (wl_display_flush(app.dpy) < 0 && errno != EAGAIN) {
            wl_display_cancel_read(app.dpy);
            goto cleanup;
        }

        struct pollfd pfds[2] = {
            { .fd = wl_fd, .events = POLLIN },
            { .fd = app.wake_pipe[0], .events = POLLIN },
        };
        int r = poll(pfds, 2, 250);
        if (r > 0 && (pfds[0].revents & POLLIN)) {
            if (wl_display_read_events(app.dpy) < 0) goto cleanup;
            if (wl_display_dispatch_pending(app.dpy) < 0) goto cleanup;
        } else {
            wl_display_cancel_read(app.dpy);
            if (r < 0 && errno != EINTR) goto cleanup;
        }
    }

cleanup:
    explicit_bzero(app.password, sizeof(app.password));
    if (app.unlocked && app.lock) {
        ext_session_lock_v1_unlock_and_destroy(app.lock);
        app.lock = NULL;
        if (app.dpy) wl_display_roundtrip(app.dpy);
    } else if (app.lock) {
        ext_session_lock_v1_destroy(app.lock);
        app.lock = NULL;
    }
    for (int i = 0; i < MAX_OUTPUTS; i++) {
        if (!app.outputs[i].in_use) continue;
        if (app.outputs[i].lock_surface) ext_session_lock_surface_v1_destroy(app.outputs[i].lock_surface);
        if (app.outputs[i].surface) wl_surface_destroy(app.outputs[i].surface);
        if (app.outputs[i].wl_out) wl_output_destroy(app.outputs[i].wl_out);
    }
    if (app.keyboard) wl_keyboard_destroy(app.keyboard);
    if (app.seat) wl_seat_destroy(app.seat);
    if (app.lock_mgr) ext_session_lock_manager_v1_destroy(app.lock_mgr);
    if (app.shm) wl_shm_destroy(app.shm);
    if (app.compositor) wl_compositor_destroy(app.compositor);
    if (app.reg) wl_registry_destroy(app.reg);
    if (app.dpy) wl_display_disconnect(app.dpy);
    if (app.bg_surf) cairo_surface_destroy(app.bg_surf);
    free(app.bg_bgra);
    if (app.xkb_state) xkb_state_unref(app.xkb_state);
    if (app.xkb_keymap) xkb_keymap_unref(app.xkb_keymap);
    if (app.xkb_ctx) xkb_context_unref(app.xkb_ctx);
    if (app.auth_thread_valid) {
        pthread_join(app.auth_thread, NULL);
        app.auth_thread_valid = false;
    }
    close(app.wake_pipe[0]);
    close(app.wake_pipe[1]);
    pthread_mutex_destroy(&app.mu);
    return ret;
}
