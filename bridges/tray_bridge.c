/*
 * evo-tray-bridge: lightweight StatusNotifierWatcher (SNI) D-Bus bridge.
 * Claims org.kde.StatusNotifierWatcher on the session bus, tracks registered
 * StatusNotifierItem services, removes departed ones on NameOwnerChanged, and
 * writes an atomic JSON list to $XDG_RUNTIME_DIR/evoshell/tray.json.
 *
 * Build:
 *   clang -O2 -Wall -Wextra bridges/tray_bridge.c -o .build/evo-tray-bridge \
 *     $(pkg-config --cflags --libs dbus-1)
 */
#define _GNU_SOURCE
#include <dbus/dbus.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAX_TRAY_ITEMS 32

typedef struct {
    char service[256];
    char path[256];
    char title[128];
    char icon[128];
} TrayItem;

static TrayItem g_items[MAX_TRAY_ITEMS];
static int g_count = 0;
static volatile sig_atomic_t g_stop = 0;
static char g_out_path[256] = "";
static char g_tmp_path[272] = "";

static void on_sig(int sig) { (void)sig; g_stop = 1; }

static void json_fprint_escaped(FILE *fp, const char *s) {
    for (const unsigned char *p = (const unsigned char *)s; p && *p; p++) {
        if (*p == '"' || *p == '\\') { fputc('\\', fp); fputc(*p, fp); }
        else if (*p < 0x20) { fputc(' ', fp); }
        else { fputc(*p, fp); }
    }
}

static void write_tray_json(void) {
    FILE *fp = fopen(g_tmp_path, "w");
    if (!fp) return;
    fputs("{\"items\":[", fp);
    for (int i = 0; i < g_count; i++) {
        if (i > 0) fputc(',', fp);
        fputs("{\"service\":\"", fp); json_fprint_escaped(fp, g_items[i].service);
        fputs("\",\"path\":\"", fp); json_fprint_escaped(fp, g_items[i].path);
        fputs("\",\"title\":\"", fp); json_fprint_escaped(fp, g_items[i].title);
        fputs("\",\"icon\":\"", fp); json_fprint_escaped(fp, g_items[i].icon);
        fputs("\"}", fp);
    }
    fputs("]}\n", fp);
    fclose(fp);
    rename(g_tmp_path, g_out_path);
}

typedef struct {
    char service[256];
    char path[256];
    int is_icon;
} PropFetchCtx;

static void on_prop_reply(DBusPendingCall *pending, void *user_data) {
    PropFetchCtx *ctx = (PropFetchCtx *)user_data;
    DBusMessage *rep = dbus_pending_call_steal_reply(pending);
    if (rep) {
        if (dbus_message_get_type(rep) == DBUS_MESSAGE_TYPE_METHOD_RETURN) {
            DBusMessageIter it, var;
            if (dbus_message_iter_init(rep, &it) && dbus_message_iter_get_arg_type(&it) == DBUS_TYPE_VARIANT) {
                dbus_message_iter_recurse(&it, &var);
                if (dbus_message_iter_get_arg_type(&var) == DBUS_TYPE_STRING) {
                    const char *val = "";
                    dbus_message_iter_get_basic(&var, &val);
                    if (val && val[0]) {
                        for (int i = 0; i < g_count; i++) {
                            if (strcmp(g_items[i].service, ctx->service) == 0 &&
                                strcmp(g_items[i].path, ctx->path) == 0) {
                                if (ctx->is_icon) {
                                    snprintf(g_items[i].icon, sizeof(g_items[i].icon), "%s", val);
                                } else {
                                    snprintf(g_items[i].title, sizeof(g_items[i].title), "%s", val);
                                }
                                write_tray_json();
                                break;
                            }
                        }
                    }
                }
            }
        }
        dbus_message_unref(rep);
    }
    dbus_pending_call_unref(pending);
}

static void fetch_item_prop_async(DBusConnection *conn, const char *svc, const char *path, const char *prop, int is_icon) {
    DBusMessage *req = dbus_message_new_method_call(svc, path, "org.freedesktop.DBus.Properties", "Get");
    if (!req) return;
    const char *iface = "org.kde.StatusNotifierItem";
    dbus_message_append_args(req, DBUS_TYPE_STRING, &iface, DBUS_TYPE_STRING, &prop, DBUS_TYPE_INVALID);
    DBusPendingCall *pending = NULL;
    if (dbus_connection_send_with_reply(conn, req, &pending, 200) && pending) {
        PropFetchCtx *ctx = (PropFetchCtx *)calloc(1, sizeof(PropFetchCtx));
        if (ctx) {
            snprintf(ctx->service, sizeof(ctx->service), "%s", svc);
            snprintf(ctx->path, sizeof(ctx->path), "%s", path);
            ctx->is_icon = is_icon;
            if (!dbus_pending_call_set_notify(pending, on_prop_reply, ctx, free)) {
                free(ctx);
                dbus_pending_call_unref(pending);
            }
        } else {
            dbus_pending_call_unref(pending);
        }
    }
    dbus_message_unref(req);
}

static void register_item(DBusConnection *conn, const char *sender, const char *arg) {
    char svc[256] = "";
    char path[256] = "/StatusNotifierItem";
    if (arg && arg[0] == '/') {
        snprintf(svc, sizeof(svc), "%s", sender ? sender : "");
        snprintf(path, sizeof(path), "%s", arg);
    } else if (arg && arg[0]) {
        snprintf(svc, sizeof(svc), "%s", arg);
    } else {
        snprintf(svc, sizeof(svc), "%s", sender ? sender : "");
    }
    if (!svc[0]) return;

    int idx = -1;
    for (int i = 0; i < g_count; i++) {
        if (strcmp(g_items[i].service, svc) == 0 && strcmp(g_items[i].path, path) == 0) {
            idx = i;
            break;
        }
    }
    if (idx < 0) {
        if (g_count >= MAX_TRAY_ITEMS) return;
        idx = g_count++;
        memset(&g_items[idx], 0, sizeof(TrayItem));
        snprintf(g_items[idx].service, sizeof(g_items[idx].service), "%s", svc);
        snprintf(g_items[idx].path, sizeof(g_items[idx].path), "%s", path);
    }
    write_tray_json();
    fetch_item_prop_async(conn, svc, path, "Title", 0);
    fetch_item_prop_async(conn, svc, path, "IconName", 1);
}

static void remove_by_service(const char *svc) {
    if (!svc || !svc[0]) return;
    int changed = 0;
    for (int i = 0; i < g_count; ) {
        if (strcmp(g_items[i].service, svc) == 0) {
            memmove(&g_items[i], &g_items[i + 1], (size_t)(g_count - i - 1) * sizeof(TrayItem));
            g_count--;
            changed = 1;
        } else {
            i++;
        }
    }
    if (changed) write_tray_json();
}

static DBusHandlerResult handle_watcher(DBusConnection *conn, DBusMessage *msg, void *userdata) {
    (void)userdata;
    if (dbus_message_is_method_call(msg, "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierItem")) {
        const char *arg = "";
        DBusError err;
        dbus_error_init(&err);
        dbus_message_get_args(msg, &err, DBUS_TYPE_STRING, &arg, DBUS_TYPE_INVALID);
        dbus_error_free(&err);
        register_item(conn, dbus_message_get_sender(msg), arg);
        DBusMessage *rep = dbus_message_new_method_return(msg);
        if (rep) { dbus_connection_send(conn, rep, NULL); dbus_message_unref(rep); }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (dbus_message_is_method_call(msg, "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierHost")) {
        DBusMessage *rep = dbus_message_new_method_return(msg);
        if (rep) { dbus_connection_send(conn, rep, NULL); dbus_message_unref(rep); }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (dbus_message_is_method_call(msg, "org.freedesktop.DBus.Properties", "Get")) {
        const char *iface = "", *prop = "";
        DBusError err;
        dbus_error_init(&err);
        if (dbus_message_get_args(msg, &err, DBUS_TYPE_STRING, &iface, DBUS_TYPE_STRING, &prop, DBUS_TYPE_INVALID)) {
            if (strcmp(prop, "IsStatusNotifierHostRegistered") == 0 ||
                strcmp(prop, "ProtocolVersion") == 0 ||
                strcmp(prop, "RegisteredStatusNotifierItems") == 0) {
                DBusMessage *rep = dbus_message_new_method_return(msg);
                if (rep) {
                    DBusMessageIter it, var;
                    dbus_message_iter_init_append(rep, &it);
                    if (strcmp(prop, "IsStatusNotifierHostRegistered") == 0) {
                        dbus_bool_t b = TRUE;
                        dbus_message_iter_open_container(&it, DBUS_TYPE_VARIANT, "b", &var);
                        dbus_message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b);
                        dbus_message_iter_close_container(&it, &var);
                    } else if (strcmp(prop, "ProtocolVersion") == 0) {
                        dbus_int32_t v = 0;
                        dbus_message_iter_open_container(&it, DBUS_TYPE_VARIANT, "i", &var);
                        dbus_message_iter_append_basic(&var, DBUS_TYPE_INT32, &v);
                        dbus_message_iter_close_container(&it, &var);
                    } else {
                        DBusMessageIter arr;
                        dbus_message_iter_open_container(&it, DBUS_TYPE_VARIANT, "as", &var);
                        dbus_message_iter_open_container(&var, DBUS_TYPE_ARRAY, "s", &arr);
                        for (int i = 0; i < g_count; i++) {
                            char full[520];
                            snprintf(full, sizeof(full), "%s%s", g_items[i].service, g_items[i].path);
                            const char *p = full;
                            dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &p);
                        }
                        dbus_message_iter_close_container(&var, &arr);
                        dbus_message_iter_close_container(&it, &var);
                    }
                    dbus_connection_send(conn, rep, NULL);
                    dbus_message_unref(rep);
                }
            } else {
                DBusMessage *rep = dbus_message_new_error(msg, DBUS_ERROR_UNKNOWN_PROPERTY, "Unknown property");
                if (rep) {
                    dbus_connection_send(conn, rep, NULL);
                    dbus_message_unref(rep);
                }
            }
        }
        dbus_error_free(&err);
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    if (dbus_message_is_method_call(msg, "org.freedesktop.DBus.Properties", "GetAll")) {
        DBusMessage *rep = dbus_message_new_method_return(msg);
        if (rep) {
            DBusMessageIter it, dict, entry, var, arr;
            dbus_message_iter_init_append(rep, &it);
            dbus_message_iter_open_container(&it, DBUS_TYPE_ARRAY, "{sv}", &dict);

            const char *k1 = "IsStatusNotifierHostRegistered";
            dbus_bool_t b = TRUE;
            dbus_message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
            dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &k1);
            dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "b", &var);
            dbus_message_iter_append_basic(&var, DBUS_TYPE_BOOLEAN, &b);
            dbus_message_iter_close_container(&entry, &var);
            dbus_message_iter_close_container(&dict, &entry);

            const char *k2 = "ProtocolVersion";
            dbus_int32_t v = 0;
            dbus_message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
            dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &k2);
            dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "i", &var);
            dbus_message_iter_append_basic(&var, DBUS_TYPE_INT32, &v);
            dbus_message_iter_close_container(&entry, &var);
            dbus_message_iter_close_container(&dict, &entry);

            const char *k3 = "RegisteredStatusNotifierItems";
            dbus_message_iter_open_container(&dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
            dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &k3);
            dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, "as", &var);
            dbus_message_iter_open_container(&var, DBUS_TYPE_ARRAY, "s", &arr);
            for (int i = 0; i < g_count; i++) {
                char full[520];
                snprintf(full, sizeof(full), "%s%s", g_items[i].service, g_items[i].path);
                const char *p = full;
                dbus_message_iter_append_basic(&arr, DBUS_TYPE_STRING, &p);
            }
            dbus_message_iter_close_container(&var, &arr);
            dbus_message_iter_close_container(&entry, &var);
            dbus_message_iter_close_container(&dict, &entry);

            dbus_message_iter_close_container(&it, &dict);
            dbus_connection_send(conn, rep, NULL);
            dbus_message_unref(rep);
        }
        return DBUS_HANDLER_RESULT_HANDLED;
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static DBusHandlerResult handle_filter(DBusConnection *conn, DBusMessage *msg, void *userdata) {
    (void)conn; (void)userdata;
    if (dbus_message_is_signal(msg, "org.freedesktop.DBus", "NameOwnerChanged")) {
        const char *name = "", *old_owner = "", *new_owner = "";
        DBusError err;
        dbus_error_init(&err);
        if (dbus_message_get_args(msg, &err,
            DBUS_TYPE_STRING, &name,
            DBUS_TYPE_STRING, &old_owner,
            DBUS_TYPE_STRING, &new_owner,
            DBUS_TYPE_INVALID)) {
            if (new_owner && !new_owner[0]) {
                remove_by_service(name);
            }
        }
        dbus_error_free(&err);
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

int main(void) {
    signal(SIGINT, on_sig);
    signal(SIGTERM, on_sig);
    signal(SIGPIPE, SIG_IGN);
    prctl(PR_SET_PDEATHSIG, SIGTERM);

    const char *rt = getenv("XDG_RUNTIME_DIR");
    char dir[256];
    if (!rt || rt[0] != '/') {
        snprintf(dir, sizeof(dir), "/run/user/%u/evoshell", (unsigned)geteuid());
    } else {
        snprintf(dir, sizeof(dir), "%s/evoshell", rt);
    }
    mkdir(dir, 0700);
    snprintf(g_out_path, sizeof(g_out_path), "%s/tray.json", dir);
    snprintf(g_tmp_path, sizeof(g_tmp_path), "%s/tray.json.tmp", dir);

    DBusError err;
    dbus_error_init(&err);
    DBusConnection *conn = dbus_bus_get(DBUS_BUS_SESSION, &err);
    if (!conn || dbus_error_is_set(&err)) {
        dbus_error_free(&err);
        return 1;
    }

    int rc = dbus_bus_request_name(conn, "org.kde.StatusNotifierWatcher",
        DBUS_NAME_FLAG_REPLACE_EXISTING | DBUS_NAME_FLAG_ALLOW_REPLACEMENT, &err);
    if (dbus_error_is_set(&err) || (rc != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER && rc != DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER)) {
        fprintf(stderr, "evo-tray-bridge: name request failed (rc=%d): %s\n", rc, err.message ? err.message : "busy");
        dbus_error_free(&err);
        return 1;
    }
    dbus_error_free(&err);
    write_tray_json();

    dbus_bus_add_match(conn, "type='signal',interface='org.freedesktop.DBus',member='NameOwnerChanged'", &err);
    dbus_error_free(&err);
    dbus_connection_add_filter(conn, handle_filter, NULL, NULL);

    static const DBusObjectPathVTable vtable = {
        .unregister_function = NULL,
        .message_function = handle_watcher,
    };
    dbus_connection_register_object_path(conn, "/StatusNotifierWatcher", &vtable, NULL);

    while (!g_stop) {
        if (!dbus_connection_read_write_dispatch(conn, 250)) break;
    }
    return 0;
}
