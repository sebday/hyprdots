/*
 * evo-polkit-bridge: native PolkitAgentListener bridge using libpolkit-agent-1.
 * Registers with polkitd for the active session, sends elevation requests to
 * evo-overlays over $XDG_RUNTIME_DIR/evoshell/ipc.sock, receives the user's
 * password over a private 0600 Unix socket ($XDG_RUNTIME_DIR/evoshell/polkit-reply.sock),
 * authenticates via PolkitAgentSession, and immediately explicit_bzero's all secret bytes.
 *
 * Build:
 *   clang -O2 -Wall -Wextra bridges/polkit_bridge.c -o .build/evo-polkit-bridge \
 *     $(pkg-config --cflags --libs polkit-agent-1)
 */
#define _GNU_SOURCE
#define POLKIT_AGENT_I_KNOW_API_IS_SUBJECT_TO_CHANGE
#include <errno.h>
#include <glib.h>
#include <glib-unix.h>
#include <polkit/polkit.h>
#include <polkitagent/polkitagent.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static GMainLoop *g_loop = NULL;
static int g_reply_listen_fd = -1;
static char g_reply_sock_path[256] = "";

typedef struct {
    GTask *task;
    PolkitAgentSession *session;
    PolkitIdentity *identity;
    GCancellable *cancellable;
    gulong cancel_id;
    guint cancel_idle_id;
    gchar *cookie;
    gchar *message;
    gchar *user;
    gchar *program;
    gchar *command_line;
    gchar *last_error;
    gboolean cancelled;
    gboolean completed;
} AuthReq;

static AuthReq *g_active = NULL;

static void json_escape_append(GString *out, const char *s) {
    if (!s) return;
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        unsigned char c = *p;
        if (c == '"' || c == '\\') {
            g_string_append_c(out, '\\');
            g_string_append_c(out, (char)c);
        } else if (c == '\n') {
            g_string_append(out, "\\n");
        } else if (c == '\r') {
            g_string_append(out, "\\r");
        } else if (c == '\t') {
            g_string_append(out, "\\t");
        } else if (c < 0x20) {
            g_string_append_c(out, ' ');
        } else {
            g_string_append_c(out, (char)c);
        }
    }
}

static void send_ipc_json(const char *line) {
    const char *override = getenv("EVOSHELL_IPC_SOCK");
    char path[256];
    if (override && override[0]) {
        snprintf(path, sizeof(path), "%s", override);
    } else {
        const char *rt = getenv("XDG_RUNTIME_DIR");
        if (!rt || rt[0] != '/') return;
        snprintf(path, sizeof(path), "%s/evoshell/ipc.sock", rt);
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

static void notify_ui_begin(const char *cookie, const char *message, const char *user,
                            const char *program, const char *command_line, const char *err_msg) {
    GString *s = g_string_new("{\"cmd\":\"polkit_prompt\",\"cookie\":\"");
    json_escape_append(s, cookie);
    g_string_append(s, "\",\"message\":\"");
    json_escape_append(s, message);
    g_string_append(s, "\",\"user\":\"");
    json_escape_append(s, user);
    g_string_append(s, "\",\"program\":\"");
    json_escape_append(s, program ? program : "");
    g_string_append(s, "\",\"command_line\":\"");
    json_escape_append(s, command_line ? command_line : "");
    g_string_append(s, "\",\"error\":\"");
    json_escape_append(s, err_msg ? err_msg : "");
    g_string_append(s, "\"}\n");
    send_ipc_json(s->str);
    g_string_free(s, TRUE);
}

static void notify_ui_finish(const char *cookie) {
    GString *s = g_string_new("{\"cmd\":\"polkit_close\",\"cookie\":\"");
    json_escape_append(s, cookie ? cookie : "");
    g_string_append(s, "\"}\n");
    send_ipc_json(s->str);
    g_string_free(s, TRUE);
}

static void auth_req_free(AuthReq *req) {
    if (!req) return;
    if (g_active == req) g_active = NULL;
    if (req->cancel_idle_id) {
        g_source_remove(req->cancel_idle_id);
        req->cancel_idle_id = 0;
    }
    if (req->cancellable) {
        if (req->cancel_id) {
            g_cancellable_disconnect(req->cancellable, req->cancel_id);
            req->cancel_id = 0;
        }
        g_object_unref(req->cancellable);
        req->cancellable = NULL;
    }
    if (req->session) {
        g_signal_handlers_disconnect_by_data(req->session, req);
        g_object_unref(req->session);
    }
    if (req->identity) g_object_unref(req->identity);
    if (req->task) g_object_unref(req->task);
    g_free(req->cookie);
    g_free(req->message);
    g_free(req->user);
    g_free(req->program);
    g_free(req->command_line);
    g_free(req->last_error);
    g_free(req);
}

static void start_polkit_session(AuthReq *req, const char *err_msg);

static gboolean on_auth_cancel_idle(gpointer user_data) {
    AuthReq *req = (AuthReq *)user_data;
    if (req != g_active || req->completed) return G_SOURCE_REMOVE;
    req->cancel_idle_id = 0;
    req->cancelled = TRUE;
    notify_ui_finish(req->cookie);
    if (req->session) {
        polkit_agent_session_cancel(req->session);
    } else {
        req->completed = TRUE;
        g_task_return_new_error(req->task, POLKIT_ERROR, POLKIT_ERROR_CANCELLED, "Authentication cancelled");
        auth_req_free(req);
    }
    return G_SOURCE_REMOVE;
}

static void on_auth_cancelled(GCancellable *cancellable, gpointer user_data) {
    (void)cancellable;
    AuthReq *req = (AuthReq *)user_data;
    if (!req || req->completed) return;
    req->cancelled = TRUE;
    if (!req->cancel_idle_id) {
        req->cancel_idle_id = g_idle_add(on_auth_cancel_idle, req);
    }
}

static void on_session_request(PolkitAgentSession *session, gchar *request, gboolean echo_on, gpointer user_data) {
    (void)session;
    (void)request;
    (void)echo_on;
    AuthReq *req = (AuthReq *)user_data;
    if (!req || req->completed) return;
    notify_ui_begin(req->cookie, req->message, req->user, req->program, req->command_line, req->last_error);
}

static void on_session_completed(PolkitAgentSession *session, gboolean gained_auth, gpointer user_data) {
    (void)session;
    AuthReq *req = (AuthReq *)user_data;
    if (!req || req->completed) return;

    if (gained_auth || req->cancelled) {
        req->completed = TRUE;
        notify_ui_finish(req->cookie);
        if (req->cancelled) {
            g_task_return_new_error(req->task, POLKIT_ERROR, POLKIT_ERROR_CANCELLED, "Authentication cancelled");
        } else {
            g_task_return_boolean(req->task, TRUE);
        }
        auth_req_free(req);
        return;
    }

    /* Wrong password: start a fresh PolkitAgentSession and ask UI to retry with error highlight */
    g_signal_handlers_disconnect_by_data(req->session, req);
    g_clear_object(&req->session);
    start_polkit_session(req, "Authentication failed");
}

static void on_session_show_error(PolkitAgentSession *session, gchar *text, gpointer user_data) {
    (void)session;
    AuthReq *req = (AuthReq *)user_data;
    if (!req || req->completed) return;
    const char *msg = (text && text[0]) ? text : "Authentication failed";
    g_free(req->last_error);
    req->last_error = g_strdup(msg);
    notify_ui_begin(req->cookie, req->message, req->user, req->program, req->command_line, req->last_error);
}

static void on_session_show_info(PolkitAgentSession *session, gchar *text, gpointer user_data) {
    (void)session; (void)text; (void)user_data;
}

static void start_polkit_session(AuthReq *req, const char *err_msg) {
    g_free(req->last_error);
    req->last_error = (err_msg && err_msg[0]) ? g_strdup(err_msg) : NULL;
    req->session = polkit_agent_session_new(req->identity, req->cookie);
    g_signal_connect(req->session, "request", G_CALLBACK(on_session_request), req);
    g_signal_connect(req->session, "completed", G_CALLBACK(on_session_completed), req);
    g_signal_connect(req->session, "show-error", G_CALLBACK(on_session_show_error), req);
    g_signal_connect(req->session, "show-info", G_CALLBACK(on_session_show_info), req);
    if (req->last_error) {
        notify_ui_begin(req->cookie, req->message, req->user, req->program, req->command_line, req->last_error);
    }
    polkit_agent_session_initiate(req->session);
}

/* ---- Private reply socket from evo-overlays UI ---- */

static gboolean on_reply_readable(gint fd, GIOCondition cond, gpointer user_data) {
    (void)cond; (void)user_data;
    for (;;) {
        int c = accept4(fd, NULL, NULL, SOCK_CLOEXEC);
        if (c < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK) break;
            break;
        }
        struct timeval rtv = { .tv_sec = 0, .tv_usec = 500000 };
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &rtv, sizeof(rtv));
        struct ucred cred;
        socklen_t cred_len = sizeof(cred);
        if (getsockopt(c, SOL_SOCKET, SO_PEERCRED, &cred, &cred_len) != 0 || cred.uid != geteuid()) {
            close(c);
            continue;
        }
        char buf[1024];
        memset(buf, 0, sizeof(buf));
        size_t total = 0;
        while (total < sizeof(buf) - 1) {
            ssize_t r = recv(c, buf + total, sizeof(buf) - 1 - total, 0);
            if (r < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (r == 0) break;
            total += (size_t)r;
            if (memchr(buf, '\n', total) != NULL) break;
        }
        buf[total] = '\0';
        close(c);
        if (total == 0 || !g_active || g_active->completed) {
            explicit_bzero(buf, sizeof(buf));
            continue;
        }
        /* Format: "OK\t<cookie>\t<password>\n" or "CANCEL\t<cookie>\n" */
        char *nl = strchr(buf, '\n');
        if (nl) *nl = '\0';
        char *t1 = strchr(buf, '\t');
        if (!t1) {
            explicit_bzero(buf, sizeof(buf));
            continue;
        }
        *t1 = '\0';
        char *cookie = t1 + 1;
        char *t2 = strchr(cookie, '\t');
        char *pw = NULL;
        if (t2) {
            *t2 = '\0';
            pw = t2 + 1;
        }
        if (strcmp(cookie, g_active->cookie) == 0) {
            if (strcmp(buf, "OK") == 0 && pw && g_active->session) {
                g_clear_pointer(&g_active->last_error, g_free);
                polkit_agent_session_response(g_active->session, pw);
            } else if (strcmp(buf, "CANCEL") == 0) {
                g_active->cancelled = TRUE;
                if (g_active->session) {
                    polkit_agent_session_cancel(g_active->session);
                } else {
                    g_active->completed = TRUE;
                    notify_ui_finish(g_active->cookie);
                    g_task_return_new_error(g_active->task, POLKIT_ERROR, POLKIT_ERROR_CANCELLED, "Authentication cancelled");
                    auth_req_free(g_active);
                }
            }
        }
        explicit_bzero(buf, sizeof(buf));
    }
    return G_SOURCE_CONTINUE;
}

/* ---- PolkitAgentListener subclass ---- */

#define EVO_TYPE_POLKIT_LISTENER (evo_polkit_listener_get_type())
G_DECLARE_FINAL_TYPE(EvoPolkitListener, evo_polkit_listener, EVO, POLKIT_LISTENER, PolkitAgentListener)

struct _EvoPolkitListener {
    PolkitAgentListener parent_instance;
};

G_DEFINE_TYPE(EvoPolkitListener, evo_polkit_listener, POLKIT_AGENT_TYPE_LISTENER)

static gchar *identity_to_username(PolkitIdentity *id) {
    if (POLKIT_IS_UNIX_USER(id)) {
        const gchar *name = polkit_unix_user_get_name(POLKIT_UNIX_USER(id));
        if (name && name[0]) return g_strdup(name);
        uid_t uid = (uid_t)polkit_unix_user_get_uid(POLKIT_UNIX_USER(id));
        struct passwd *pw = getpwuid(uid);
        if (pw && pw->pw_name && pw->pw_name[0]) return g_strdup(pw->pw_name);
        return g_strdup_printf("%u", (unsigned)uid);
    }
    struct passwd *pw = getpwuid(geteuid());
    if (pw && pw->pw_name && pw->pw_name[0]) return g_strdup(pw->pw_name);
    const char *env_u = getenv("USER");
    if (env_u && env_u[0]) return g_strdup(env_u);
    return g_strdup("unknown");
}

static void evo_polkit_init_auth(
    PolkitAgentListener *listener,
    const gchar *action_id,
    const gchar *message,
    const gchar *icon_name,
    PolkitDetails *details,
    const gchar *cookie,
    GList *identities,
    GCancellable *cancellable,
    GAsyncReadyCallback callback,
    gpointer user_data
) {
    (void)action_id; (void)icon_name;
    GTask *task = g_task_new(listener, cancellable, callback, user_data);
    if (cancellable && g_cancellable_is_cancelled(cancellable)) {
        g_task_return_new_error(task, POLKIT_ERROR, POLKIT_ERROR_CANCELLED, "Authentication cancelled");
        g_object_unref(task);
        return;
    }
    if (!identities || !identities->data) {
        g_task_return_new_error(task, POLKIT_ERROR, POLKIT_ERROR_FAILED, "No identities provided");
        g_object_unref(task);
        return;
    }
    if (g_active) {
        g_task_return_new_error(task, POLKIT_ERROR, POLKIT_ERROR_FAILED, "Another authentication is already active");
        g_object_unref(task);
        return;
    }

    PolkitIdentity *id = POLKIT_IDENTITY(g_object_ref(identities->data));
    const char *detail_prog = details ? polkit_details_lookup(details, "program") : NULL;
    const char *detail_cmd = details ? polkit_details_lookup(details, "command_line") : NULL;

    AuthReq *req = g_new0(AuthReq, 1);
    req->task = task;
    req->identity = id;
    req->cookie = g_strdup(cookie ? cookie : "");
    req->message = g_strdup(message ? message : "Authentication required");
    req->user = identity_to_username(id);
    req->program = g_strdup(detail_prog ? detail_prog : "");
    req->command_line = g_strdup(detail_cmd ? detail_cmd : "");
    g_active = req;

    if (cancellable) {
        req->cancellable = g_object_ref(cancellable);
        req->cancel_id = g_cancellable_connect(cancellable, G_CALLBACK(on_auth_cancelled), req, NULL);
    }

    if (req->cancelled) {
        return;
    }

    start_polkit_session(req, NULL);
}

static gboolean evo_polkit_finish_auth(PolkitAgentListener *listener, GAsyncResult *res, GError **error) {
    (void)listener;
    return g_task_propagate_boolean(G_TASK(res), error);
}

static void evo_polkit_listener_class_init(EvoPolkitListenerClass *klass) {
    PolkitAgentListenerClass *lc = POLKIT_AGENT_LISTENER_CLASS(klass);
    lc->initiate_authentication = evo_polkit_init_auth;
    lc->initiate_authentication_finish = evo_polkit_finish_auth;
}

static void evo_polkit_listener_init(EvoPolkitListener *self) {
    (void)self;
}

static gboolean on_unix_sig(gpointer user_data) {
    (void)user_data;
    if (g_loop) g_main_loop_quit(g_loop);
    return G_SOURCE_REMOVE;
}

int main(void) {
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    signal(SIGPIPE, SIG_IGN);

    const char *rt = getenv("XDG_RUNTIME_DIR");
    if (!rt || rt[0] != '/') {
        fprintf(stderr, "evo-polkit-bridge: XDG_RUNTIME_DIR is unset or invalid; refusing /tmp fallback\n");
        return 1;
    }
    char dir[256];
    snprintf(dir, sizeof(dir), "%s/evoshell", rt);
    mode_t old_mask = umask(0077);
    mkdir(dir, 0700);
    snprintf(g_reply_sock_path, sizeof(g_reply_sock_path), "%s/polkit-reply.sock", dir);
    unlink(g_reply_sock_path);

    g_reply_listen_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (g_reply_listen_fd < 0) {
        umask(old_mask);
        return 1;
    }
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, g_reply_sock_path, sizeof(addr.sun_path) - 1);
    if (bind(g_reply_listen_fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        umask(old_mask);
        close(g_reply_listen_fd);
        return 1;
    }
    umask(old_mask);
    chmod(g_reply_sock_path, 0600);
    if (listen(g_reply_listen_fd, 8) < 0) {
        unlink(g_reply_sock_path);
        close(g_reply_listen_fd);
        return 1;
    }

    GError *err = NULL;
    PolkitSubject *subject = polkit_unix_session_new_for_process_sync(getpid(), NULL, &err);
    if (!subject) {
        fprintf(stderr, "evo-polkit-bridge: session lookup failed: %s\n", err ? err->message : "unknown");
        g_clear_error(&err);
        unlink(g_reply_sock_path);
        close(g_reply_listen_fd);
        return 1;
    }

    EvoPolkitListener *listener = g_object_new(EVO_TYPE_POLKIT_LISTENER, NULL);
    gpointer reg_handle = polkit_agent_listener_register(
        POLKIT_AGENT_LISTENER(listener),
        POLKIT_AGENT_REGISTER_FLAGS_NONE,
        subject,
        "/org/evoshell/PolicyKit1/AuthenticationAgent",
        NULL,
        &err
    );
    if (!reg_handle) {
        fprintf(stderr, "evo-polkit-bridge: register failed: %s\n", err ? err->message : "unknown");
        g_clear_error(&err);
        g_object_unref(listener);
        g_object_unref(subject);
        unlink(g_reply_sock_path);
        close(g_reply_listen_fd);
        return 1;
    }

    g_unix_fd_add(g_reply_listen_fd, G_IO_IN, on_reply_readable, NULL);
    g_unix_signal_add(SIGTERM, on_unix_sig, NULL);
    g_unix_signal_add(SIGINT, on_unix_sig, NULL);

    g_loop = g_main_loop_new(NULL, FALSE);
    g_main_loop_run(g_loop);

    if (g_active) {
        AuthReq *req = g_active;
        req->cancelled = TRUE;
        if (!req->completed) {
            req->completed = TRUE;
            notify_ui_finish(req->cookie);
            if (req->session) {
                polkit_agent_session_cancel(req->session);
            }
            if (req->task) {
                g_task_return_new_error(req->task, POLKIT_ERROR, POLKIT_ERROR_CANCELLED, "Authentication cancelled");
            }
        }
        auth_req_free(req);
    }

    polkit_agent_listener_unregister(reg_handle);
    g_main_loop_unref(g_loop);
    g_object_unref(listener);
    g_object_unref(subject);
    unlink(g_reply_sock_path);
    close(g_reply_listen_fd);
    return 0;
}
