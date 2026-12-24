// SPDX-License-Identifier: GPL-2.0-only
// GTK 3 test app of tools/xdgportal: opens a file through GtkFileChooserNative (the portal path), prints what it got
// back and sends a GNotification. Stays up until killed.
#include <gtk/gtk.h>

#define DIALOG_DELAY_MS 1500

static void announce(GApplication *app, const char *body)
{
    GNotification *note = g_notification_new("GTK picked a file");
    g_notification_set_body(note, body);
    g_application_send_notification(app, "picked", note);
    g_object_unref(note);
}

static void on_response(GtkNativeDialog *dialog, int response, gpointer app)
{
    if (response != GTK_RESPONSE_ACCEPT) {
        g_print("XDGDEMO gtk cancelled\n");
        return;
    }
    char *path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
    char *content = NULL;
    GError *error = NULL;
    if (path && g_file_get_contents(path, &content, NULL, &error)) {
        g_strstrip(content);
        g_print("XDGDEMO gtk picked=%s content=%s\n", path, content);
        announce(G_APPLICATION(app), content);
    } else {
        g_print("XDGDEMO gtk unreadable=%s: %s\n", path ? path : "(none)", error ? error->message : "no file name");
        g_clear_error(&error);
    }
    g_free(content);
    g_free(path);
}

static gboolean open_dialog(gpointer app)
{
    GtkWindow *window = gtk_application_get_active_window(GTK_APPLICATION(app));
    GtkFileChooserNative *dialog =
        gtk_file_chooser_native_new("GTK open", window, GTK_FILE_CHOOSER_ACTION_OPEN, NULL, NULL);
    g_signal_connect(dialog, "response", G_CALLBACK(on_response), app);
    gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
    return G_SOURCE_REMOVE;
}

static void on_activate(GtkApplication *app, gpointer unused)
{
    (void)unused;
    GtkWidget *window = gtk_application_window_new(app);
    gtk_window_set_default_size(GTK_WINDOW(window), 360, 160);
    gtk_container_add(GTK_CONTAINER(window), gtk_label_new("XdgDemo GTK"));
    gtk_widget_show_all(window);
    g_print("XDGDEMO gtk window\n");
    g_timeout_add(DIALOG_DELAY_MS, open_dialog, app);
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    GtkApplication *app = gtk_application_new("org.orientos.XdgDemo", G_APPLICATION_DEFAULT_FLAGS);
    g_signal_connect(app, "activate", G_CALLBACK(on_activate), NULL);
    int status = g_application_run(G_APPLICATION(app), argc, argv);
    g_object_unref(app);
    return status;
}
