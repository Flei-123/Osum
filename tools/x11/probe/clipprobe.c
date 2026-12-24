// SPDX-License-Identifier: GPL-2.0-only
// Test program of the x11 gate: one source built against GTK 2 (an X11 client) and GTK 3 (a Wayland client), so both
// ends of the clipboard bridge behave the same. usage: clipprobe <tag>
//   key y  copy "from-<tag>" to the CLIPBOARD        key p  paste the CLIPBOARD and print it
#include <gtk/gtk.h>
#include <stdio.h>

static const char *tag;

static void on_paste(GtkClipboard *clipboard, const gchar *text, gpointer data)
{
    printf("PROBE %s paste=%s\n", tag, text ? text : "(none)");
}

static gboolean on_key(GtkWidget *widget, GdkEventKey *event, gpointer data)
{
    const char *name = gdk_keyval_name(event->keyval);
    GtkClipboard *clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);

    printf("PROBE %s key=%s\n", tag, name ? name : "?");
    if (g_strcmp0(name, "y") == 0) {
        char *text = g_strdup_printf("from-%s", tag);
        gtk_clipboard_set_text(clipboard, text, -1);
        printf("PROBE %s copied=%s\n", tag, text);
        g_free(text);
    } else if (g_strcmp0(name, "p") == 0) {
        gtk_clipboard_request_text(clipboard, on_paste, NULL);
    }
    return TRUE;
}

static gboolean on_button(GtkWidget *widget, GdkEventButton *event, gpointer data)
{
    if (event->type == GDK_BUTTON_PRESS)
        printf("PROBE %s click=%u at %d,%d\n", tag, event->button, (int)event->x, (int)event->y);
    return TRUE;
}

static void on_map(GtkWidget *widget, gpointer data)
{
    printf("PROBE %s window\n", tag);
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    gtk_init(&argc, &argv);
    tag = argc > 1 ? argv[1] : "probe";

    GtkWidget *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(window), tag);
    gtk_window_set_default_size(GTK_WINDOW(window), 220, 140);
    gtk_container_add(GTK_CONTAINER(window), gtk_label_new(tag));
    gtk_widget_add_events(window, GDK_BUTTON_PRESS_MASK | GDK_KEY_PRESS_MASK);
    g_signal_connect(window, "key-press-event", G_CALLBACK(on_key), NULL);
    g_signal_connect(window, "button-press-event", G_CALLBACK(on_button), NULL);
    g_signal_connect(window, "map", G_CALLBACK(on_map), NULL);
    g_signal_connect(window, "destroy", G_CALLBACK(gtk_main_quit), NULL);
    gtk_widget_show_all(window);
    gtk_main();
    return 0;
}
