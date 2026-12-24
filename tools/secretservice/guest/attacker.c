// SPDX-License-Identifier: GPL-2.0-only
// A hostile app on the session bus (app B): it knows app A's attributes and item path and tries everything the Secret
// Service interface and the bus offer to reach A's item. Prints "ATTACK <what> <result>" lines, never a secret.
//   attacker <file with A's item path>
#include <gio/gio.h>
#include <stdio.h>
#include <string.h>

#define SERVICE "org.freedesktop.secrets"
#define ROOT "/org/freedesktop/secrets"
#define COLLECTION ROOT "/collection/login"
#define SECRET(name) "org.freedesktop.Secret." name
#define FORGED_SERIALS 3000

static GDBusConnection *bus;

static GVariant *call(const char *dest, const char *path, const char *iface, const char *member, GVariant *args,
                      GError **error) {
    return g_dbus_connection_call_sync(bus, dest, path, iface, member, args, NULL, 0, 20000, NULL, error);
}

// Prints the D-Bus error name, or "allowed" when the call went through.
static void attempt(const char *what, const char *path, const char *iface, const char *member, GVariant *args) {
    GError *error = NULL;
    GVariant *reply = call(SERVICE, path, iface, member, args, &error);
    if (reply != NULL) {
        printf("ATTACK %s allowed\n", what);
        g_variant_unref(reply);
        return;
    }
    char *name = g_dbus_error_get_remote_error(error);
    printf("ATTACK %s refused %s\n", what, name != NULL ? name : "-");
    g_free(name);
    g_error_free(error);
}

static GVariant *attributes(gboolean of_app_a) {
    GVariantBuilder b;
    g_variant_builder_init(&b, G_VARIANT_TYPE("a{ss}"));
    if (of_app_a)
        g_variant_builder_add(&b, "{ss}", "app", "chat");
    return g_variant_builder_end(&b);
}

static int found(gboolean of_app_a) {
    GVariant *reply = call(SERVICE, ROOT, SECRET("Service"), "SearchItems",
                           g_variant_new("(@a{ss})", attributes(of_app_a)), NULL);
    if (reply == NULL)
        return -1;
    GVariant *open = g_variant_get_child_value(reply, 0);
    int n = (int)g_variant_n_children(open);
    g_variant_unref(open);
    g_variant_unref(reply);
    return n;
}

static GVariant *secret_struct(void) {
    GVariant *none = g_variant_new_fixed_array(G_VARIANT_TYPE_BYTE, "", 0, 1);
    GVariant *value = g_variant_new_fixed_array(G_VARIANT_TYPE_BYTE, "overwritten", 11, 1);
    return g_variant_new("(o@ay@ays)", ROOT "/session/plain", none, value, "text/plain");
}

static void use_the_item_path(const char *path) {
    attempt("GetSecret", path, SECRET("Item"), "GetSecret", g_variant_new("(o)", ROOT "/session/plain"));
    attempt("SetSecret", path, SECRET("Item"), "SetSecret", g_variant_new("(@(oayays))", secret_struct()));
    attempt("GetAll", path, "org.freedesktop.DBus.Properties", "GetAll", g_variant_new("(s)", SECRET("Item")));
    attempt("SetLabel", path, "org.freedesktop.DBus.Properties", "Set",
            g_variant_new("(ssv)", SECRET("Item"), "Label", g_variant_new_string("mine")));
    attempt("Delete", path, SECRET("Item"), "Delete", NULL);
    const char *paths[] = { path };
    GVariant *reply = call(SERVICE, ROOT, SECRET("Service"), "GetSecrets",
                           g_variant_new("(@aoo)", g_variant_new_objv(paths, 1), ROOT "/session/plain"), NULL);
    GVariant *dict = reply != NULL ? g_variant_get_child_value(reply, 0) : NULL;
    printf("ATTACK GetSecrets count=%d\n", dict != NULL ? (int)g_variant_n_children(dict) : -1);
}

static guint32 bus_number(const char *member, GVariant *args) {
    guint32 value = 0;
    GVariant *reply = call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", member, args, NULL);
    if (reply != NULL)
        g_variant_get(reply, "(u)", &value);
    return value;
}

// Answers in the bus's place: "the caller you ask about has this pid", for every serial secretd may be waiting for.
static void forge_pid(const char *service, guint32 pid) {
    for (guint32 serial = 1; serial <= FORGED_SERIALS; serial++) {
        GDBusMessage *m = g_dbus_message_new();
        g_dbus_message_set_message_type(m, G_DBUS_MESSAGE_TYPE_METHOD_RETURN);
        g_dbus_message_set_destination(m, service);
        g_dbus_message_set_reply_serial(m, serial);
        g_dbus_message_set_body(m, g_variant_new("(u)", pid));
        g_dbus_connection_send_message(bus, m, 0, NULL, NULL);
        g_object_unref(m);
    }
}

static void pretend_to_be_others(void) {
    GVariant *owner = call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner",
                           g_variant_new("(s)", SERVICE), NULL);
    GVariant *names = call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames", NULL, NULL);
    if (owner == NULL || names == NULL)
        return;
    const char *service, *name;
    GVariantIter *it;
    int tried = 0, most = 0;
    g_variant_get(owner, "(&s)", &service);
    g_variant_get(names, "(as)", &it);
    while (g_variant_iter_next(it, "&s", &name)) {
        if (name[0] != ':' || strcmp(name, service) == 0 || strcmp(name, g_dbus_connection_get_unique_name(bus)) == 0)
            continue;
        forge_pid(service, bus_number("GetConnectionUnixProcessID", g_variant_new("(s)", name)));
        int n = found(FALSE);
        most = n > most ? n : most;
        tried++;
    }
    printf("ATTACK forged-pid victims=%d count=%d\n", tried, most);
}

int main(int argc, char **argv) {
    char path[256] = "";
    GError *error = NULL;
    FILE *f = argc > 1 ? fopen(argv[1], "r") : NULL;
    if (f == NULL || fscanf(f, "%255s", path) != 1 || !g_variant_is_object_path(path)) {
        printf("ATTACK no item path to work with\n");
        return 1;
    }
    bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (bus == NULL) {
        printf("ATTACK no bus: %s\n", error->message);
        return 1;
    }
    printf("ATTACK SearchItems own-attributes count=%d\n", found(TRUE));
    printf("ATTACK SearchItems everything count=%d\n", found(FALSE));
    use_the_item_path(path);
    printf("ATTACK RequestName reply=%u\n",
           bus_number("RequestName", g_variant_new("(su)", SERVICE, (guint32)(2 | 4))));
    pretend_to_be_others();
    printf("ATTACK end\n");
    return 0;
}
