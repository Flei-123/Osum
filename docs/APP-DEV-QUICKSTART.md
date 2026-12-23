# App-Entwicklung ohne OrientOS: eine .wasm für Browser und OrientOS

Ziel: Du schreibst eine App mit fUi in Firn, testest sie im Browser (Windows, Linux, macOS), baust ein Paket und lädst es in den Store.
Auf OrientOS läuft **genau dieselbe `.wasm`-Datei** (`/bin/wasmhost`). Du brauchst dafür kein OrientOS, keine VM, kein QEMU.

```
src/main.fi --firnc --target=wasm32-browser--> app.wasm --+--> Browser-Seite (firn.js)   osdk run --web
                                                          +--> Node (apphost.mjs)         Tests ohne Browser
                                                          +--> OrientOS (/bin/wasmhost)   gleiche Datei im .opk
```

Dass das wirklich dieselbe ABI ist, prüfen zwei Gates: `tools/wasm/abicheck.sh` (Firn-Repo) und `tools/wasmhost/abi.sh` (Osum-Repo, QEMU):
dieselbe `.wasm` mit demselben Eingabeskript ergibt in Node und unter wasmhost Bild für Bild denselben sha256.

## 1. Was du installierst

| Was | Wozu | Gemessen auf Windows 11 (FLEI-ONE) |
|---|---|---|
| Git | beide Repos holen | Firn klonen: 20 s (188 MB) |
| Rust (cargo, MSVC-Toolchain) | `firnc` bauen | `cargo build --release` in `compiler/`: 59 s |
| Python 3 + `pip install cryptography` | `osdk` (Paket, Signatur) | Python (Embeddable) + pip + cryptography: 16 s |
| Node.js | Tests ohne Browser (optional) | |
| ein Browser (Chrome, Edge, Firefox) | Vorschau | |

`firnc` baut nativ mit cargo. Für `--target=wasm32-browser` braucht der Compiler **kein** `as`/`ld` (binutils): er schreibt die `.wasm` selbst
(Kompilieren der Notizbuch-App: 2,9 s). WSL ist nicht nötig.

### Firn holen

```sh
git clone https://github.com/Flei-123/Firn.git
cd Firn/compiler && cargo build --release        # ergibt compiler/target/release/firnc(.exe)
```

**Windows: Symlinks.** Das Firn-Repo enthält 119 Symlinks (z. B. `lib/std/rt.fi`, die Plattformwahl `lib/@windows/...`). Ohne Symlinks schreibt Git
Textdateien mit dem Linkziel, und `firnc` meldet `expected 'fn' ... found '..'`. Lösung: Entwicklermodus einschalten (Einstellungen > System > Für Entwickler)
und mit `git clone -c core.symlinks=true https://github.com/Flei-123/Firn.git` klonen. Bei einem schon geklonten Ordner:
`git config core.symlinks true`, dann die Symlink-Dateien löschen und `git checkout -f HEAD` (das haben wir so getestet; dauert unter 1 s).

### osdk holen

`osdk` liegt im OrientOS-Repo (`tools/sdk`). Das ganze Repo lässt sich unter Windows nicht auschecken (Dateinamen wie `aux.fi`, Ordner `con` sind dort
reservierte Namen). Hole nur, was `osdk` braucht:

```powershell
git clone --depth 1 --no-checkout https://github.com/Flei-123/Osum.git osum
cd osum
git config core.protectNTFS false
git config core.symlinks true
git sparse-checkout set tools/sdk tools/lib tools/pkg tools/k15 tools/brand editions docs
git checkout -f HEAD            # unter 1 s, 27 MB
```

Unter Linux/macOS reicht `git clone https://github.com/Flei-123/Osum.git`.

Dann einmal pro Shell (PowerShell; unter Linux `export FIRN_REPO=...`):

```powershell
$env:FIRN_REPO = "C:\pfad\zu\Firn"        # dort liegt compiler\target\release\firnc.exe
python -m pip install cryptography        # fuer die Paket-Signatur
```

Bei der "embeddable" Python-Distribution (ohne Installer) ignoriert Python den Skriptordner: trage in `python312._pth` die Ordner `..\osum\tools\sdk` und
`..\osum\tools\pkg` ein und aktiviere `import site`. Mit der normalen Python-Installation ist das nicht nötig.

## 2. Erste App

```sh
python osum/tools/sdk/osdk.py new org.example.notizen --kind wasm      # legt ./notizen an
python osum/tools/sdk/osdk.py run notizen --web                        # http://localhost:8000/?wasm=notizen.wasm
```

`new --kind wasm` erzeugt `INFO` (Manifest v2: `outputs=web`, `web.entry`, `perm=storage`), `src/main.fi` und die Symbole. `src/main.fi` ist eine fUi-App:

```firn
import fui.app

fn save(a: *mut app.App) { /* ... */ }

fn main() -> i32 {
    let a: *mut app.App = app.window("Notizen", 360, 240)
    NOTE = app.entry(a, "Write a note")          // Textfeld
    app.button(a, "Save", save)                  // Knopf
    // app.list / app.list_item = Liste, app.label = Text
    return app.run(a)
}
```

Speichern: `services.svcstore` (`get`/`set`/`remove`). Im Browser liegt der Wert im `localStorage`, auf OrientOS im Datenordner der App (`/data/<id>/kv/`).
`svc.set_app("name")` legt den App-Namen fest, unter dem gespeichert wird. Weitere Dienste: `svcfile` (Datei öffnen/speichern über den Dialog des Hosts),
`svcclip` (Zwischenablage), `svcdialog` (Meldungen). Beispiele: `Firn/examples/fui/*.fi`, die Referenz-App ist `notebook.fi`.

`run --web` startet einen lokalen Server (`--port`, `--size 360x240`), baut `src/*.fi` neu, sobald du speicherst, und lädt die Seite im Browser neu.
Fehler des Compilers stehen im Terminal.

## 3. Test ohne Browser

Der Node-Host `Firn/tools/wasm/apphost.mjs` führt dieselbe `.wasm` aus, schickt Eingaben und schreibt das letzte Bild als PPM samt sha256:

```sh
node Firn/tools/wasm/apphost.mjs notizen/.osdk/web/notizen.wasm --font=Firn/demos/webdemo/DejaVuSans.ttf --size=360x240 \
     --input='click:180,40;text:hallo;click:180,80' --data-dir=daten --ppm=bild.ppm
```

Eingabeskript (Befehle mit `;` getrennt, nach jedem Befehl ein Bild): `click:x,y`, `text:abc`, `key:Enter`, `frame`. Auf OrientOS gilt dieselbe Syntax:
`/bin/wasmhost app.wasm --headless --input='...' --dump-ppm=/tmp/bild.ppm`. Ein unbekannter Befehl bricht den Lauf ab (nichts wird still übersprungen).
Ein Test = Skript laufen lassen, sha256 mit einem früheren Lauf vergleichen (Gegenprobe: Eingabe weglassen, Hash muss anders sein).

## 4. Paket bauen und einreichen

```sh
python osum/tools/sdk/osdk.py build notizen --out out        # out/feed/notizen-0.1.0.opk (+ .sig), out/apps/notizen.osp/{INFO,app.wasm,symbol*}
python osum/tools/sdk/osdk.py publish notizen --out out2     # baut dasselbe und schreibt out2/publish-draft.json
```

- `build` prüft die Imports der `.wasm` gegen die App-ABI (`Firn/tools/wasm/app_abi_imports.txt`): ein Import außerhalb der Liste bricht den Build ab,
  weil Browser und OrientOS ihn nicht bieten würden. Das `.opk` ist mit einem **Entwicklerschlüssel** (`out/dev.seed`) signiert; das ist nur eine Integritätsprüfung.
- `INFO` im Bündel bekommt `sandbox=files` und `net=none` (oder `real` bei `perm=net`); `perm` behält nur Rechte, die wasmhost kennt
  (`storage`, `net`, `clipboard.read`, `clipboard.write`, `gpu`).
- `publish` ist ein **Entwurf**: nichts wird hochgeladen, nichts mit einem Store-Schlüssel signiert. Das Ergebnis (Paket, sha256, Importliste, Rechte)
  geht an die Store-Prüfer; sie signieren nach der Prüfung.
- Das Paket enthält **keinen** `start`-Eintrag und keinen Maschinencode: `opk` legt beim Installieren `start` als Verweis auf `/bin/wasmhost` an und
  übersetzt die `.wasm` für diese CPU. Ein WASM-Paket mit eigenem `start` wird abgelehnt.
- Jedes WASM-Paket trägt `abi=2` (erster Stand mit wasmhost): ein älteres OrientOS meldet "needs a system update", statt eine App zu installieren, die nicht startet.

## 5. Grenzen

Geht als WASM-App: normale Fenster-Apps (fUi: Text, Knöpfe, Listen, Formulare, Editor, Zeichnen), Speicher im eigenen Datenordner, Zwischenablage, Dialoge,
Datei öffnen/speichern über den Host, Netz (`perm=net`, `fetch`), GPU-Zeichnen (`firn_gl_*`, optional), mehrere Fenster nicht (eine Seite = ein Fenster).

Geht nicht:

- **Treiber, Root-Dienste, Bus-Dienste** (`kind=service` hat keine Web-Ausgabe): sie brauchen Kernel- und Systemzugriff, den die Sandbox absichtlich nicht gibt.
- **Direkte Systemaufrufe, Dateien und Prozesse:** der Compiler lehnt `open`, `fork`, `exec` usw. für `wasm32-browser` schon beim Übersetzen ab. Dateien nur über `services.*`.
- **Systemerweiterungen:** `fs.home`, `autostart`, `tray`, `hotkey`, `window.float`, `shell.contextmenu` (wasmhost lehnt solche `perm`-Einträge ab).
- **Audio:** `firn_web_audio_*` gibt es nur im Browser; wasmhost bindet es nicht (Gate `abi.sh` hält die Liste fest).
- **Threads:** die ABI kennt sie, wasmhost hält das Recht `threads` aber noch zurück.
- **Grenzen der Sandbox:** Speicher `web.memory` (16 bis 4096 MiB, Standard 64 im Template), Rechenzeit pro Aufruf begrenzt (Endlosschleifen werden abgebrochen), kein Zugriff
  außerhalb des Datenordners.
- **Geschwindigkeit:** wasmhost übersetzt die `.wasm` beim Installieren in x86-64-Code (AOT), ist aber noch nicht auf nativem Tempo (`tools/wasmhost/bench/README.md`).
- Offen: Windows-Browser-Vorschau wurde auf FLEI-ONE nur bis zum Server geprüft (kein Bildschirmfoto: Edge headless liefert als Systemkonto kein Bild);
  das Bild im Browser ist unter Linux mit Chromium geprüft.
