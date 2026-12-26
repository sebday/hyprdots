/*
 * evo-notify-bridge: lightweight C libdbus bridge for org.freedesktop.Notifications.
 * Claims the freedesktop Notifications bus name and forwards Notify / CloseNotification
 * as single-line NDJSON commands over $XDG_RUNTIME_DIR/evoshell/ipc.sock.
 *
 * Build:
 *   clang -O2 -Wall -Wextra bridges/notify_bridge.c -o .build/evo-notify-bridge $(pkg-config --cflags --libs dbus-1)
 */
#define _GNU_SOURCE
#include <dbus/dbus.h>
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static volatile sig_atomic_t g_stop = 0;
static uint32_t g_next_id = 1;

static void on_sig(int sig) {
    (void)sig;
    g_stop = 1;
}

static void json_append_str(char *dst, size_t cap, size_t *pos, const char *s) {
    if (!s || cap == 0 || *pos >= cap - 1) return;
    size_t avail = cap - *pos;
    int n = snprintf(dst + *pos, avail, "%s", s);
    if (n < 0) return;
    if ((size_t)n >= avail) {
        *pos = cap - 1;
    } else {
        *pos += (size_t)n;
    }
}

static void json_append_escaped(char *dst, size_t cap, size_t *pos, const char *s) {
    if (!s || cap == 0 || *pos >= cap - 1) return;
    for (const unsigned char *p = (const unsigned char *)s; *p; ) {
        unsigned char c = *p;
        if (c < 0x80) {
            size_t need = (c == '"' || c == '\\' || c == '\n' || c == '\r' || c == '\t') ? 2 : 1;
            if (*pos + need + 8 >= cap) break;
            if (c == '"' || c == '\\') {
                dst[(*pos)++] = '\\';
                dst[(*pos)++] = (char)c;
            } else if (c == '\n') {
                dst[(*pos)++] = '\\';
                dst[(*pos)++] = 'n';
            } else if (c == '\r') {
                dst[(*pos)++] = '\\';
                dst[(*pos)++] = 'r';
            } else if (c == '\t') {
                dst[(*pos)++] = '\\';
                dst[(*pos)++] = 't';
            } else if (c < 0x20 || c == 0x7F) {
                dst[(*pos)++] = ' ';
            } else {
                dst[(*pos)++] = (char)c;
            }
            p++;
        } else {
            size_t seq_len = 0;
            if (c >= 0xC2 && c <= 0xDF) seq_len = 2;
            else if (c >= 0xE0 && c <= 0xEF) seq_len = 3;
            else if (c >= 0xF0 && c <= 0xF4) seq_len = 4;
            int valid = (seq_len >= 2);
            for (size_t k = 1; valid && k < seq_len; k++) {
                if ((p[k] & 0xC0) != 0x80) valid = 0;
            }
            if (valid) {
                if (seq_len == 3 && ((c == 0xE0 && p[1] < 0xA0) || (c == 0xED && p[1] > 0x9F))) valid = 0;
                if (seq_len == 4 && ((c == 0xF0 && p[1] < 0x90) || (c == 0xF4 && p[1] > 0x8F))) valid = 0;
            }
            if (!valid) {
                p++;
                continue;
            }
            if (*pos + seq_len + 8 >= cap) break;
            for (size_t k = 0; k < seq_len; k++) {
                dst[(*pos)++] = (char)p[k];
            }
            p += seq_len;
        }
    }
    dst[*pos] = '\0';
}

static void send_ipc_line(const char *line) {
    const char *override = getenv("EVOSHELL_IPC_SOCK");
    char path[256];
    if (override && override[0]) {
        snprintf(path, sizeof(path), "%s", override);
    } else {
        const char *rt = getenv("XDG_RUNTIME_DIR");
        if (!rt || rt[0] != '/') {
            snprintf(path, sizeof(path), "/run/user/%u/evoshell/ipc.sock", (unsigned)geteuid());
        } else {
            snprintf(path, sizeof(path), "%s/evoshell/ipc.sock", rt);
        }
    }

    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return;

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

    struct timeval tv = { .tv_sec = 0, .tv_usec = 300000 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
        size_t len = strlen(line);
        size_t sent = 0;
        while (sent < len) {
            ssize_t n = send(fd, line + sent, len - sent, MSG_NOSIGNAL);
            if (n <= 0) break;
            sent += (size_t)n;
        }
        char discard[256];
        (void)recv(fd, discard, sizeof(discard), 0);
    }
    close(fd);
}

static DBusHandlerResult handle_message(DBusConnection *conn, DBusMessage *msg, void *userdata) {
    (void)userdata;
    if (dbus_message_is_method_call(msg, "org.freedesktop.Notifications", "GetCapabilities")) {
        DBusMessage *reply = dbus_message_new_method_return(msg);
        if (!reply) return DBUS_HANDLER_RESULT_NEED_MEMORY;
        DBusMessageIter it, arr;
        dbus_message_iter_init_append(reply, &it);
        dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "s", &arr);
        const char *caps[] = { "body", "icon-static", "persistence" };
        for (size_t i = 0; i < 3; i++) {
            dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &caps[i]);
        }
        dbus_message_iter_close_container(&it, &arr);
        dbus_connection_send(conn, reply, NULL);
        dbus_message_unref(reply);
        return DBUS_HANDLER_RESULT_HANDLED;
    }

    if (dbus_message_is_method_call(msg, "org.freedesktop.Notifications", "GetServerInformation")) {
        DBusMessage *reply = dbus_message_new_method_return(msg);
        if (!reply) return DBUS_HANDLER_RESULT_NEED_MEMORY;
        const char *name = "evoshell";
        const char *vendor = "evoshell";
        const char *ver = "1.0";
        const char *spec = "1.2";
        dbus_message_append_args(reply,
            DBUS_TYPE_STRING, &name,
            DBUS_TYPE_STRING, &vendor,
            DBUS_TYPE_STRING, &ver,
            DBUS_TYPE_STRING, &spec,
            DBUS_TYPE_INVALID);
        dbus_connection_send(conn, reply, NULL);
        dbus_message_unref(reply);
        return DBUS_HANDLER_RESULT_HANDLED;
    }

    if (dbus_message_is_method_call(msg, "org.freedesktop.Notifications", "CloseNotification")) {
        uint32_t id = 0;
        DBusError err;
        dbus_error_init(&err);
        if (dbus_message_get_args(msg, &err, DBUS_TYPE_UINT32, &id, DBUS_TYPE_INVALID)) {
            char buf[128];
            snprintf(buf, sizeof(buf), "{\"cmd\":\"notify_close\",\"id\":%u}\n", id);
            send_ipc_line(buf);
        }
        dbus_error_free(&err);
        DBusMessage *reply = dbus_message_new_method_return(msg);
        if (reply) {
            dbus_connection_send(conn, reply, NULL);
            dbus_message_unref(reply);
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }

    if (dbus_message_is_method_call(msg, "org.freedesktop.Notifications", "Notify")) {
        DBusMessageIter it;
        const char *app_name = "";
        uint32_t replaces_id = 0;
        const char *app_icon = "";
        const char *summary = "";
        const char *body = "";
        int32_t timeout = -1;
        int urgency = 1;
        char glyph[64] = "";
        char image_path[512] = "";
        char exec_argv[1024] = "";

        if (dbus_message_iter_init(msg, &it)) {
            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_STRING)
                dbus_message_iter_get_basic(&it, &app_name);
            dbus_message_iter_next(&it);

            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_UINT32)
                dbus_message_iter_get_basic(&it, &replaces_id);
            dbus_message_iter_next(&it);

            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_STRING)
                dbus_message_iter_get_basic(&it, &app_icon);
            dbus_message_iter_next(&it);

            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_STRING)
                dbus_message_iter_get_basic(&it, &summary);
            dbus_message_iter_next(&it);

            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_STRING)
                dbus_message_iter_get_basic(&it, &body);
            dbus_message_iter_next(&it);

            /* actions: as (skip) */
            dbus_message_iter_next(&it);

            /* hints: a{sv} */
            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_ARRAY) {
                DBusMessageIter hints;
                dbus_message_iter_recurse(&it, &hints);
                while (dbus_message_iter_get_arg_type(&hints) == DBUS_TYPE_DICT_ENTRY) {
                    DBusMessageIter entry, var;
                    const char *hk = "";
                    dbus_message_iter_recurse(&hints, &entry);
                    if (dbus_message_iter_get_arg_type(&entry) == DBUS_TYPE_STRING) {
                        dbus_message_iter_get_basic(&entry, &hk);
                    }
                    if (dbus_message_iter_next(&entry) && dbus_message_iter_get_arg_type(&entry) == DBUS_TYPE_VARIANT) {
                        dbus_message_iter_recurse(&entry, &var);
                        int vt = dbus_message_iter_get_arg_type(&var);
                        if (strcmp(hk, "urgency") == 0 && vt == DBUS_TYPE_BYTE) {
                            unsigned char u = 1;
                            dbus_message_iter_get_basic(&var, &u);
                            urgency = (int)u;
                        } else if (strcmp(hk, "evoshell-glyph") == 0 && vt == DBUS_TYPE_STRING) {
                            const char *gs = "";
                            dbus_message_iter_get_basic(&var, &gs);
                            snprintf(glyph, sizeof(glyph), "%s", gs ? gs : "");
                        } else if ((strcmp(hk, "image-path") == 0 || strcmp(hk, "image_path") == 0) && vt == DBUS_TYPE_STRING) {
                            const char *ip = "";
                            dbus_message_iter_get_basic(&var, &ip);
                            snprintf(image_path, sizeof(image_path), "%s", ip ? ip : "");
                        } else if (strcmp(hk, "evoshell-exec-argv") == 0 && vt == DBUS_TYPE_STRING) {
                            const char *ea = "";
                            dbus_message_iter_get_basic(&var, &ea);
                            snprintf(exec_argv, sizeof(exec_argv), "%s", ea ? ea : "");
                        }
                    }
                    dbus_message_iter_next(&hints);
                }
            }
            dbus_message_iter_next(&it);

            if (dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_INT32)
                dbus_message_iter_get_basic(&it, &timeout);
        }

        uint32_t id = replaces_id != 0 ? replaces_id : g_next_id++;
        if (g_next_id == 0) g_next_id = 1;

        char json[8192];
        size_t pos = 0;
        /* Reserve tail space per field so closing JSON delimiters always fit cleanly */
        const size_t body_cap = sizeof(json) - 2048;
        const size_t tail_cap = sizeof(json) - 96;
        int n0 = snprintf(json, sizeof(json),
            "{\"cmd\":\"notify\",\"id\":%u,\"urgency\":%d,\"timeout\":%d,\"app\":\"",
            id, urgency, timeout);
        if (n0 > 0) {
            pos = (size_t)n0 < sizeof(json) ? (size_t)n0 : sizeof(json) - 1;
        }
        json_append_escaped(json, body_cap, &pos, app_name);
        json_append_str(json, sizeof(json), &pos, "\",\"summary\":\"");
        json_append_escaped(json, body_cap, &pos, summary);
        json_append_str(json, sizeof(json), &pos, "\",\"body\":\"");
        json_append_escaped(json, body_cap, &pos, body);
        json_append_str(json, sizeof(json), &pos, "\",\"glyph\":\"");
        json_append_escaped(json, tail_cap, &pos, glyph);
        json_append_str(json, sizeof(json), &pos, "\",\"icon\":\"");
        json_append_escaped(json, tail_cap, &pos, app_icon);
        json_append_str(json, sizeof(json), &pos, "\",\"image_path\":\"");
        json_append_escaped(json, tail_cap, &pos, image_path);
        json_append_str(json, sizeof(json), &pos, "\",\"exec_argv\":\"");
        json_append_escaped(json, tail_cap, &pos, exec_argv);
        json_append_str(json, sizeof(json), &pos, "\"}\n");

        send_ipc_line(json);

        DBusMessage *reply = dbus_message_new_method_return(msg);
        if (reply) {
            dbus_message_append_args(reply, DBUS_TYPE_UINT32, &id, DBUS_TYPE_INVALID);
            dbus_connection_send(conn, reply, NULL);
            dbus_message_unref(reply);
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }

    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

int main(void) {
    signal(SIGINT, on_sig);
    signal(SIGTERM, on_sig);
    signal(SIGPIPE, SIG_IGN);
    /* Auto-exit when parent evo-overlays exits */
    prctl(PR_SET_PDEATHSIG, SIGTERM);

    DBusError err;
    dbus_error_init(&err);
    DBusConnection *conn = dbus_bus_get(DBUS_BUS_SESSION, &err);
    if (!conn || dbus_error_is_set(&err)) {
        fprintf(stderr, "evo-notify-bridge: dbus connect failed: %s\n", err.message ? err.message : "unknown");
        dbus_error_free(&err);
        return 1;
    }

    int rc = dbus_bus_request_name(conn, "org.freedesktop.Notifications",
        DBUS_NAME_FLAG_REPLACE_EXISTING | DBUS_NAME_FLAG_ALLOW_REPLACEMENT, &err);
    if (dbus_error_is_set(&err) || (rc != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER && rc != DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER)) {
        fprintf(stderr, "evo-notify-bridge: name request failed (rc=%d): %s\n", rc, err.message ? err.message : "busy");
        dbus_error_free(&err);
        return 1;
    }

    static const DBusObjectPathVTable vtable = {
        .unregister_function = NULL,
        .message_function = handle_message,
    };
    dbus_connection_register_object_path(conn, "/org/freedesktop/Notifications", &vtable, NULL);

    while (!g_stop) {
        if (!dbus_connection_read_write_dispatch(conn, 250)) {
            break;
        }
    }
    return 0;
}
