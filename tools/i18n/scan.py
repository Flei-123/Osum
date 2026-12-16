#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os
import re
import sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))

WOERTER = [
    "Einstellungen", "Darstellung", "Bildschirm", "Benutzer",
    "Farbschema", "Hintergrundbild", "Uebernehmen", "Aufloesung",
    "Zeitzone", "Adresse beziehen", "Kennwort", "Neues Kennwort",
    "Noch einmal", "Taskleiste", "Schreibtisch", "kein Akku",
    "kein Netz", "Programm suchen", "Ausfuehren", "Umbenennen",
    "Loeschen", "Oeffnen", "Neuer Ordner", "Aktualisieren", "Beenden",
    "Nach Name", "Nach Groesse", "Umgekehrt", "Wirklich loeschen",
    "Groesse", "Rechte", "Ansicht", "Stueck", "Oktette", "Ordner",
    "Quelldatei", "gefunden", "geschrieben", "gesetzt fuer",
    "gestartet", "gespeichert", "uebernommen", "kopiert",
    "Eingaben", "Zeichen", "Wurzel",
    "Übernehmen", "Auflösung", "Ausführen", "Löschen", "Öffnen",
    "Nach Größe", "Wirklich löschen", "Größe", "Größte", "Stück",
    "gesetzt für", "Menü", "vortäuschen", "Fläche", "Schlüssel",
    "Zurück", "Nächstes", "Vorwärts", "Ausgewählt", "lädt",
]
FALLBACK = re.compile(r"\b[A-ZÄÖÜa-zäöü]*(ue|ae|oe)[a-z]{2,}\b")
FALLBACK_OK = {"guest", "queue", "value", "values", "true", "blue",
             "aeon", "oeuvre", "cue", "due", "issue", "rue", "sue"}

OBERFLAECHE = [
    "kernel/user/settings.fi",
    "kernel/user/settings/setacct.fi",
    "kernel/user/settings/setacctbook.fi",
    "kernel/user/settings/setacctbuf.fi",
    "kernel/user/settings/setacctent.fi",
    "kernel/user/settings/setacctlock.fi",
    "kernel/user/settings/setacctnet.fi",
    "kernel/user/settings/setacctprog.fi",
    "kernel/user/settings/setacctproto.fi",
    "kernel/user/settings/setacctrights.fi",
    "kernel/user/settings/setacctrun.fi",
    "kernel/user/settings/setaccttile.fi",
    "kernel/user/settings/setacctzone.fi",
    "kernel/user/settings/setbase.fi",
    "kernel/user/settings/setbuild.fi",
    "kernel/user/settings/setcore.fi",
    "kernel/user/settings/setdevice.fi",
    "kernel/user/settings/setpages.fi",
    "kernel/user/settings/setsysbase.fi",
    "kernel/user/settings/setsysnet.fi",
    "kernel/user/settings/setsysask.fi",
    "kernel/user/settings/setsysmanid.fi",
    "kernel/user/settings/setsysmanbind.fi",
    "kernel/user/settings/setsyspkg.fi",
    "kernel/user/settings/setsyscat.fi",
    "kernel/user/taskbar.fi",
    "kernel/user/taskbar/tbbase.fi",
    "kernel/user/taskbar/tbhpaint.fi",
    "kernel/user/taskbar/tbhstep.fi",
    "kernel/user/taskbar/tbhtip.fi",
    "kernel/user/taskbar/tbinput.fi",
    "kernel/user/taskbar/tblayout.fi",
    "kernel/user/taskbar/tbmetrics.fi",
    "kernel/user/taskbar/tbbarbase.fi",
    "kernel/user/taskbar/tbbarnode.fi",
    "kernel/user/taskbar/tbbandpaint.fi",
    "kernel/user/taskbar/tbbarclick.fi",
    "kernel/user/taskbar/tbbarpump.fi",
    "kernel/user/taskbar/paint/tbpfield.fi",
    "kernel/user/taskbar/paint/tbpglyph.fi",
    "kernel/user/taskbar/paint/tbphint.fi",
    "kernel/user/taskbar/paint/tbpnav.fi",
    "kernel/user/taskbar/paint/tbppins.fi",
    "kernel/user/taskbar/paint/tbpplug.fi",
    "kernel/user/taskbar/paint/tbprun.fi",
    "kernel/user/taskbar/paint/tbpstart.fi",
    "kernel/user/taskbar/paint/tbptrace.fi",
    "kernel/user/taskbar/tbpopup.fi",
    "kernel/user/taskbar/tbsbase.fi",
    "kernel/user/taskbar/tbsbattery.fi",
    "kernel/user/taskbar/tbsconf.fi",
    "kernel/user/taskbar/tbsdiag.fi",
    "kernel/user/taskbar/tbsfield.fi",
    "kernel/user/taskbar/tbsplug.fi",
    "kernel/user/desktop.fi",
    "kernel/user/explorer.fi",
    "kernel/user/explorer/expbase.fi",
    "kernel/user/explorer/expmenu.fi",
    "kernel/user/explorer/expnav.fi",
    "kernel/user/explorer/expwork.fi",
    "kernel/user/launcher.fi",
    "kernel/user/launcher/lnbest.fi",
    "kernel/user/launcher/lnbuild.fi",
    "kernel/user/launcher/lnconf.fi",
    "kernel/user/launcher/lnctx.fi",
    "kernel/user/launcher/lndebug.fi",
    "kernel/user/launcher/lnfind.fi",
    "kernel/user/launcher/lngeom.fi",
    "kernel/user/launcher/lnhome.fi",
    "kernel/user/launcher/lnlaunch.fi",
    "kernel/user/launcher/lnmru.fi",
    "kernel/user/launcher/lnpins.fi",
    "kernel/user/launcher/lnpower.fi",
    "kernel/user/launcher/lnrects.fi",
    "kernel/user/launcher/lnstate.fi",
    "kernel/user/launcher/lntiles.fi",
    "kernel/user/launcher/lnw11cb.fi",
    "kernel/user/fuiapp/host/hbase.fi",
    "kernel/user/fuiapp/host/hdraw.fi",
    "kernel/user/fuiapp/host/hevent.fi",
    "kernel/user/fuiapp/host/axtree/haxbase.fi",
    "kernel/user/fuiapp/host/axtree/haxbbase.fi",
    "kernel/user/fuiapp/host/axtree/haxmove.fi",
    "kernel/user/fuiapp/host/axtree/haxnode.fi",
    "kernel/user/fuiapp/host/axtree/haxrun.fi",
    "kernel/user/fuiapp/host/event/hevbase.fi",
    "kernel/user/fuiapp/host/event/hevdown.fi",
    "kernel/user/fuiapp/host/event/hevkey.fi",
    "kernel/user/fuiapp/host/event/hevwin.fi",
    "kernel/user/fuiapp/host/layout/hlhit.fi",
    "kernel/user/fuiapp/host/layout/hlcard.fi",
    "kernel/user/fuiapp/host/layout/hlsep.fi",
    "kernel/user/fuiapp/host/layout/hlplace.fi",
    "kernel/user/fuiapp/host/layout/hltext.fi",
    "kernel/user/fuiapp/host/window/hwbase.fi",
    "kernel/user/fuiapp/host/window/hwdirty.fi",
    "kernel/user/fuiapp/host/window/hwring.fi",
    "kernel/user/fuiapp/host/window/hwcore.fi",
    "kernel/user/fuiapp/host/window/hwmetric.fi",
    "kernel/user/fuiapp/host/window/hwpaint.fi",
    "kernel/user/fuiapp/host/window/hwtext.fi",
    "kernel/user/uitheme/thtokens.fi",
    "kernel/user/uitheme/thengine.fi",
    "kernel/user/uitheme/thapply.fi",
    "kernel/user/uitheme/thbase.fi",
    "kernel/user/uitheme/thcolor.fi",
    "kernel/user/uitheme/thfile.fi",
    "kernel/user/uitheme/thload.fi",
    "kernel/user/uitheme/thprobe.fi",
    "kernel/user/uitheme/thpush.fi",
    "kernel/user/uitheme/thquery.fi",
    "kernel/user/fuiapp/hosthead.fi",
    "kernel/user/uikit/uiglyph.fi",
    "kernel/user/uikit/uisys.fi",
    "kernel/user/fuiapp/hoststart.fi",
    "kernel/user/fuiapp/hostwin.fi",
    "kernel/user/msg.fi",
    "kernel/ui/wm.fi",
    "kernel/ui/wm/wmtrust.fi",
    "kernel/ui/wm/wmtrustmsg.fi",
    "kernel/ui/wm/wmtrustpaint.fi",
]

QUELLEN = ["kernel"]
EXCEPTIONS = ["kernel/user/i18nt.fi"]


def literale(line):
    aus = []
    i = 0
    n = len(line)
    while i < n:
        c = line[i]
        if c == "/" and i + 1 < n and line[i + 1] == "/":
            break
        if c == '"':
            j = i + 1
            buf = []
            while j < n:
                if line[j] == "\\" and j + 1 < n:
                    buf.append(line[j:j + 2])
                    j += 2
                    continue
                if line[j] == '"':
                    break
                buf.append(line[j])
                j += 1
            aus.append("".join(buf))
            i = j + 1
            continue
        i += 1
    return aus


def erlaubt(text):
    t = text.strip()
    if not t:
        return True
    if t.startswith("/"):
        return True
    if re.match(r"^[a-z0-9]+: ", t):
        return True
    if re.match(r"^[a-z0-9_]+(\.[a-z0-9_]+)+(\\0)*$", t):
        return True
    if re.match(r"^[ ]?[a-z0-9_]+=", t):
        return True
    return False


def list_check(root):
    if len(sys.argv) > 1:
        return
    missing = [r for r in OBERFLAECHE
             if not os.path.isfile(os.path.join(root, r))]
    if missing:
        for r in missing:
            print("scan: EXECUTED, BUT NOT THERE: %s" % r)
        raise SystemExit(2)


def check(path_2, streng):
    treffer = []
    try:
        roh = open(path_2, "rb").read().decode("utf-8", "replace")
    except OSError:
        print("scan: EXECUTED, BUT NOT THERE: %s" % path_2)
        raise SystemExit(2)
    for nr, line in enumerate(roh.split("\n"), 1):
        for lit in literale(line):
            if erlaubt(lit):
                continue
            klar = lit.replace("\\0", "").replace("\\n", " ") \
                      .replace("\\t", " ")
            for w in WOERTER:
                if w in klar:
                    treffer.append((path_2, nr, w, klar.strip()))
                    break
            else:
                if not streng:
                    continue
                m = FALLBACK.search(klar)
                if m and m.group(0).lower() not in FALLBACK_OK \
                        and len(klar.strip()) > 6:
                    treffer.append((path_2, nr, m.group(0), klar.strip()))
    return treffer


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    list_check(root)
    surface = []
    rest = []
    for basis in QUELLEN:
        start = os.path.join(root, basis)
        if not os.path.isdir(start):
            continue
        for folder, _dirs, dateien in os.walk(start):
            for d in sorted(dateien):
                if not d.endswith(".fi"):
                    continue
                p = os.path.join(folder, d)
                rel = os.path.relpath(p, root).replace(os.sep, "/")
                if rel in EXCEPTIONS:
                    continue
                if rel in OBERFLAECHE:
                    surface += check(p, True)
                else:
                    rest += check(p, False)
    for path_2, nr, word_2, text in surface:
        print("%s:%d: '%s' in \"%s\"" % (path_2, nr, word_2, text[:70]))
    print("found: %d" % len(surface))
    print("not in the catalog, but counted (own windows and"
          " uebersetzt): %d" % len(rest))
    for path_2, nr, word_2, text in rest:
        print("    %s:%d: '%s'" % (path_2, nr, word_2))
    return 1 if surface else 0


sys.exit(main())
