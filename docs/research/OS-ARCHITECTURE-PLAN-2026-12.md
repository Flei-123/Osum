# OrientOS / Osum – Architektur-Plan „schnell, leicht, universell“

Stand: 17.12.2026 · Autor: JARVIS (Solo, ohne Sub-Agenten) · Basis: Repo `Flei-123/Osum` `origin/main` (00d9d8c9e, Feed 8923) + Web-Recherche
Status-Tags im ganzen Dokument:
- **[belegt-repo]**: im Repo gemessen oder dokumentiert (Datei genannt)
- **[belegt-web]**: externe Quelle (Link in Kapitel 11)
- **[Annahme]**: begründete Schätzung, nicht gemessen
- **[offen]**: offene Frage, muss gemessen oder entschieden werden

Leseregel: Jede Zahl ohne Tag ist ein **Ziel** (Budget), kein Messwert.

---

## 1. Executive Summary

**Was gebaut wird:** Ein Code-Stamm (Osum-Kern + OrientOS-Oberfläche) in vier Profilen: *Embedded*, *Mobile*, *Desktop* und *Server*. Dazu kommt ein getrennter, statischer Mikrocontroller-Kern **Osum-µ**, der Bibliotheken, IPC-ABI und Treibermodell mit Osum teilt. Ein einziges Kernel-Binary von 2 KB (Zephyr-Klasse) bis 2 TB (Server-Klasse) ist nicht seriös. Kein OS der Analyse schafft das. Der Konflikt wird deshalb über einen **gemeinsamen Code-Stamm mit zwei Kern-Varianten** gelöst, nicht über ein einziges Binary.

**Kernentscheidungen (Details in den ADRs):**

1. **Kern-Typ:** „Framekernel-Hybrid“. Ein kleiner privilegierter Kern liefert Speicher, Scheduler, Capabilities, IPC und Interrupts. Er hat einen **eng begrenzten unsicheren Unterbau** (nach dem Vorbild Asterinas/OSTD). Die Kern-Komponenten laufen im selben Adressraum, sind aber in sicherem Firn geschrieben. **Treiber laufen in Domänen**: Hot-Path-Treiber für NVMe, virtio, xHCI/HID und Display sind nativ im Kern. Alles aus Linux oder fremden Quellen läuft in **isolierten Treiber-Domänen** (eigener Adressraum + IOMMU). Warum nicht reiner Mikrokern: HongMeng zeigt, dass im Allzweckbetrieb die IPC-*Häufigkeit* um das 70-Fache steigt und auf Phones 2–3× Leistung kostet [belegt-web: OSDI'24]. Warum nicht reiner Monolith: Treiber sind die Hauptfehlerquelle, und Linux-Fremdcode im Ring 0 ist das größte Sicherheitsrisiko.
2. **Sprache:** **Firn bleibt die Implementierungssprache.** Der Bestand umfasst 873.171 `.fi`-Zeilen [belegt-repo: docs/research/OS-DEEP-RESEARCH-2026-12.md]. Die Messwerte sind tragbar: Geomean 1,20× gcc -O2 im `fast`-Profil und 1,29× im `safe`-Profil auf 20 Benchmarks [belegt-repo: Archiv „Firn vs C Benchmark“]. Der Compiler ist schnell (Selbstbau mit 49,6k Zeilen in 7,5 s). Dafür gibt es **harte Auflagen**: `unsafe` nur im Kern-Unterbau mit Ratsche, kein Fremd-C außerhalb `compat/`, Spezifikation der Sprachsemantik und Fuzzing des Compilers. Für ein *neues* OS ohne Vorleistung wäre Rust die rationalere Wahl, wegen Ökosystem, Verus-Verifikation [belegt-web: Atmosphere SOSP'25] und 1000× niedrigerer Speicherfehler-Dichte in Android [belegt-web: Google 2025]. Das wird offen benannt (ADR-B1).
3. **Treiber-Strategie:** Ein eigenes, kleines Treibermodell. **Linux-Treiber werden aus dem Quellcode** gegen eine gemeinsame Schicht (linuxkpi) **neu gebaut**, so wie FreeBSD drm-kmod [belegt-web] und Genode `dde_linux` [belegt-web]. Sie kommen als signierte Store-Pakete und laufen in Treiber-Domänen. Fertige `.ko`-Dateien werden nie geladen. GPU-3D läuft über Linux-DRM-Treiber plus **Mesa** (Vulkan, Zink für GL). Ein eigener 3D-Stack wird nur für Intel-Display, Blit und Compositor gepflegt (ADR-D2, Owner-Entscheidung r1831).
4. **I/O:** Asynchrone **Submission/Completion-Ringe** als Standardschnittstelle für Block, Netz und IPC-Bulk, aber **capability-geprüft und ohne Kernel-Polling-Threads im Standard**. Grund: io_uring war 2022 Ursache von 60 % der bei Googles Bug-Bounty eingereichten Kernel-Exploits, und Google hat es auf ChromeOS, Android-Apps und den eigenen Servern abgeschaltet [belegt-web].
5. **Speicher:** Ein unveränderliches, komprimiertes System-Image (EROFS-artig, verity-geprüft), A/B-Slots und CoW-Datendateisystem mit Snapshots. Bei Updates gibt es kein „Paket ins System schreiben“.
6. **Grafik:** Der Compositor wandert aus Ring 0 in einen **Userspace-Dienst** mit KMS-artiger Kern-API. Das ist ein Bruch mit dem heutigen Stand: Heute liegen `kernel/ui` mit 34.759 Zeilen und der WM im Kern [belegt-repo]. Wayland gibt es für Fremd-Apps, ein natives fUi-Protokoll für eigene Apps. Ziel sind 120 Hz und Input→Photon ≤ 2 Frames.
7. **App-Modell:** Signierte Pakete (`.opk` → `.osp`), Manifest-Rechte mit Default-Deny, **Datei-Sandbox standardmäßig an** (heute nutzt sie keines der 15 ausgelieferten Pakete [belegt-repo]) und gemeinsame Laufzeiten (glibc-Runtime, Wine-Runtime) statt Container pro App.
8. **Kompatibilität:** Linux-ABI als Personality im Kern (heute laufen 134 CLI-Tools [belegt-repo]), Windows über Wine als Store-Runtime, WASM nativ. **Android-Apps nicht vor Phase 3.**
9. **Server:** Ein Hypervisor-Modul (VT-x/AMD-V/ARM EL2) plus ein schlanker VMM im Userspace (Firecracker-Klasse: < 125 ms Boot, < 5 MiB Overhead pro VM [belegt-web: NSDI'20]), Container über die vorhandenen `ctr`-Grenzen + OCI-Import und Storage-Pools auf dem CoW-FS.
10. **Ehrlichkeit über das Ziel „das schnellste“:** Heute ist Osum bei einfachen Syscalls und IPC **schneller als Linux in QEMU** (Pipe-RTT 6,6 µs gegen 38,2 µs, futex 4,5 µs gegen 33,5 µs). Bei Datei-Metadaten ist es **3,5–4,9× langsamer** (create, unlink, mkdir) und beim großen Schreiben 7,4× langsamer (64 MiB) [belegt-repo: docs/speed-osum-vs-linux.md]. „Schnellstes OS“ ist ein Messziel pro Benchmark, kein Zustand.

**Größte Risiken:** Treiberbreite, GPU-3D, ein Ein-Personen-Ökosystem (Owner + KI-Worker), Testflut (955 Gates [belegt-repo]) und Fremdcode-Sicherheit. Kapitel 7 behandelt sie im Detail.

---

## 2. Recherche-Teil

### 2.1 Vergleichstabelle

| System | Kern-Typ | Sprache | Treiber | Stärke (belegt) | Schwäche / Grund für Erfolg oder Scheitern | Lektion für uns |
|---|---|---|---|---|---|---|
| **Linux** | Monolith, ladbare Module | C, zunehmend Rust (Nova, Tyr [belegt-web]) | in-kernel, riesige Breite | Hardware-Breite, PREEMPT_RT seit 6.12 im Mainline [belegt-web], io_uring-Durchsatz nahe SPDK bei genug Kernen [belegt-web] | Keine stabile In-Kernel-ABI, Treiber im Ring 0, io_uring als Exploit-Quelle (60 % der kCTF-Einreichungen 2022) [belegt-web] | Treiber **aus Quellcode** nutzen, nie Binär-ABI versprechen. Neue schnelle Schnittstellen nur mit Capability-Prüfung |
| **Android** | Linux + Binder + ART | Java/Kotlin, C++, Rust | Vendor-HAL | Rust senkt Speicherfehler-Dichte 1000× gegenüber C/C++, Speicherfehler-Anteil < 20 % aller Lücken 2025 [belegt-web] | Hoher RAM-Bedarf: Go-Edition braucht ab Android 16 4 GB [belegt-web]. Binder-RTT ca. 70 µs bei 8 B in der VTS-Beispielmessung [belegt-web, alt] | Speichersicheres Implementieren wirkt messbar. Das App-Rechte-Modell kopieren, die RAM-Diät nicht |
| **ChromeOS** | Linux | C/C++ | Linux | Verified Boot (A/B-Firmware, A/B-Root, dm-verity bei Bedarf statt Vorab-Hash) [belegt-web] | Die Vorab-Prüfung der ganzen Partition hätte ≥ 5 s Boot gekostet, deshalb Prüfung on-demand [belegt-web] | Root-Verifikation **blockweise bei Bedarf**, nie vorab |
| **Windows NT** | Hybrid | C/C++ | WDM/WDF, stabile Treiber-ABI | Treiber-ABI-Stabilität → riesiges Hardware-Ökosystem [Annahme, allgemein bekannt] | Idle-RAM 2–9 GB je nach Messung, schwach belegt [belegt-web, Qualität niedrig] | Eine stabile **Treiber-ABI** ist ein Ökosystem-Hebel, braucht aber ein festes Modell |
| **macOS/XNU** | Hybrid (Mach + BSD) | C/C++/Swift | DriverKit (Userspace) | Treiber in Userspace verlagert (DriverKit) [Annahme, öffentlich bekannt] | Mach-IPC teuer, Hybrid aus Performancegründen | Userspace-Treiber gehen **mit** einem klaren Framework |
| **FreeBSD** | Monolith | C | eigene + **LinuxKPI/drm-kmod** | amdgpu/i915 über LinuxKPI aus Linux-Quellen [belegt-web] | Ständiges Nachziehen der Linux-Version, Freezes/Slowdowns in drm-515+ [belegt-web] | LinuxKPI funktioniert, ist aber **Dauerarbeit**. Versionen fest pinnen und automatisieren |
| **seL4** | Mikrokern, formal verifiziert | C + Isabelle-Beweis | Userspace | IPC ~316 Zyklen (Cortex-A9), < 900 Zyklen Round-Trip x86 mit MCS [belegt-web] | Nackter Kern ohne OS. Allzweck braucht ein OS drumherum (LionsOS, Sculpt) | IPC-Fastpath: Register-Übergabe, kein Kopieren |
| **LionsOS (auf seL4)** | statisch, komponentiert | C | Userspace, sehr klein | Netzwerk-Treiber ~400 Zeilen gegen ~3k bei Linux [belegt-web, Folien]. Laut Paper schneller als Linux bei kontextwechsel-intensiven Lasten [belegt-web] | Statisches Design, schmaler Einsatzbereich | IPC-Kosten sind **lösbar**, wenn die Komponenten schlank sind. Zahlen selbst prüfen |
| **QNX** | Mikrokern | C | Userspace | Industriestandard Auto/Echtzeit [Annahme] | proprietär | Message-Passing + Prioritätsvererbung für Echtzeit |
| **Fuchsia/Zircon** | „pragmatischer“ Message-Passing-Kern, > 170 Syscalls [belegt-web] | C++/Rust | Userspace (DFv2) | Lief nachts als Ersatz-OS auf allen Nest Hubs (2021) [belegt-web] | Google: „erreicht die Performance-Ziele noch nicht“ [belegt-web, ältere Doku]. 16 % des Teams entlassen 2023 [belegt-web] | Ohne App-Ökosystem bleibt selbst Google bei Nischengeräten |
| **HongMeng / HarmonyOS NEXT** | Mikrokern, Produktion | C | Userspace + Treiber-Container | Mehrere zehn Millionen Geräte. Lösung für das IPC-Problem: Dienste koppeln, Isolationsklassen [belegt-web: OSDI'24] | IPC-Häufigkeit ×70 im Allzweckbetrieb, 2–3× Verlust auf Phones vor den Optimierungen [belegt-web] | **Isolationsklassen** statt Dogma, enge Dienste zusammenlegen |
| **Genode / Sculpt** | Framework über Mikrokernen | C++ | Linux-Treiber via `dde_linux` als Sandbox-Komponenten (i915-Display, WLAN, USB, Audio), Linux 6.12 → 6.18 [belegt-web] | Fremdtreiber isoliert pro Komponente | Kleines Ökosystem | Genau unser Treiber-Domänen-Modell, nur ausgereift. Abschauen |
| **Redox** | Mikrokern | Rust | Userspace | relibc in Rust, rustc/Cargo laufen nativ (2026) [belegt-web] | Seit 2015 pre-stable, wenig Hardware [belegt-web] | Rust allein macht kein OS fertig. Hardware entscheidet |
| **Asterinas** | Framekernel | Rust | in-kernel, sicher | Linux-ABI mit > 210 Syscalls, LMbench 1,08× Linux, Redis 1,31×, SQLite 0,85×, TCB 14 % [belegt-web: ATC'25] | Nur Single-Core gemessen, keine Linux-Module [belegt-web] | **Framekernel = Leistung des Monolithen + kleine unsafe-Basis.** Vorbild für ADR-A1 |
| **Theseus** | Single-Address-Space, intralingual | Rust | in-kernel | Live-Evolution, Fehlerwiederherstellung durch minimalen „State Spill“ [belegt-web: OSDI'20] | Kein POSIX [belegt-web] | Komponentengrenzen ohne Zustandsverschleppung → Neustartbarkeit |
| **Hubris** | statischer Mikrokern (MCU) | Rust | Userspace-Tasks | Keine dynamische Allokation, keine Laufzeit-Tasks, Supervisor-Restart [belegt-web] | Nur MCU, statisch | Vorbild für **Osum-µ** |
| **Haiku/BeOS** | Hybrid | C++ | in-kernel | Reaktive UI dank durchgehender Threads im Toolkit [Annahme] | Treiber- und App-Lücke | UI-Reaktivität ist eine Architektur-Frage (Threads, Prioritäten) |
| **Plan 9** | Monolith, alles ist Datei | C | in-kernel | 9P, per-Prozess-Namespaces [Annahme, Lehrbuch] | Kein Ökosystem | Namespaces pro Prozess sind das sauberste Sandbox-Primitiv |
| **SerenityOS** | Monolith | C++ | eigene | Alles selbst gebaut, starke Community [Annahme] | Hardware-Breite gering | Community-Effekt durch Transparenz |
| **Unikraft** | Unikernel | C | im Image | Images ~1 MB, < 10 MB RAM, Gast-Boot ~1 ms (Gesamt 3–40 ms, VMM-dominiert) [belegt-web: EuroSys'21] | Ein Prozess, kein Mehrbenutzer | **Server-Profil**: VM-Gäste mit Unikernel-Profil möglich |
| **MirageOS** | Unikernel | OCaml | im Image | typsicher, klein [Annahme] | Nische | wie oben |
| **Firecracker** | VMM (Rust, KVM) | Rust | virtio-Minimalsatz | < 125 ms bis App-Code, < 5 MiB pro VM, 150 VMs/s pro Host [belegt-web: NSDI'20] | nur Linux/KVM | Vorbild für unseren VMM im Server-Profil |
| **Zephyr** | RTOS | C | eigene | 2–8 KB ROM minimal, < 5 KB RAM [belegt-web] | kein MMU-OS | Messlatte für Osum-µ |
| **Atmosphere** | verifizierter Mikrokern | Rust + Verus | Userspace | voll funktional verifiziert, ~2 Personenjahre [belegt-web: SOSP'25] | jung | Verifikation ist **bezahlbar geworden**, aber nur mit Rust/Verus |

### 2.2 Lessons Learned (10 Sätze, die den Plan formen)

1. **Treiber töten OS-Projekte, nicht Kernel-Design.** Redox, Haiku, Serenity und Fuchsia scheitern oder stocken an Hardware-Breite und Apps, nicht an IPC-Zyklen. Konsequenz: Der Linux-Quelltext-Weg (FreeBSD, Genode) hat Vorrang vor Eleganz.
2. **IPC-Kosten pro Aufruf sind gelöst, IPC-Häufigkeit nicht.** seL4 liegt bei ~300 Zyklen [belegt-web]. HongMeng zeigt aber den Faktor 70 bei der Häufigkeit [belegt-web]. Konsequenz: Komponenten nach Kopplung schneiden und Hot-Paths im selben Adressraum halten.
3. **Sichere Sprache wirkt messbar.** Android: 1000× niedrigere Dichte von Speicherfehlern in Rust [belegt-web]. Konsequenz: Das `safe`-Profil von Firn ist Pflicht, die `unsafe`-Fläche wird gemessen.
4. **Schnelle neue Kern-Schnittstellen sind Angriffsfläche.** io_uring [belegt-web]. Konsequenz: Ringe ja, aber mit Capabilities, ohne SQPOLL im Standard, mit kleinem Opcode-Satz.
5. **Verified Boot geht nur on-demand performant.** ChromeOS [belegt-web].
6. **A/B mit automatischem Rollback ist Stand der Technik** (ChromeOS, Android update_engine) [belegt-web].
7. **Linux-ABI-Kompatibilität ist mit akzeptabler Leistung machbar** (Asterinas > 210 Syscalls bei ~Linux-Niveau [belegt-web], Osum heute bei Linux-Parität für die meisten einfachen Syscalls [belegt-repo]).
8. **Statische Systeme sind für MCU überlegen** (Hubris, Zephyr), für Desktop untauglich. Konsequenz: zwei Kern-Varianten.
9. **Verifikation ist bezahlbar für den Kern-Unterbau** (Atmosphere ~2 PJ [belegt-web]), nicht fürs ganze OS.
10. **Ökosystem schlägt Technik.** Fuchsia hatte Google-Ressourcen und blieb auf Nest Hubs [belegt-web]. Konsequenz: Fremd-Apps (Linux, Wine, Web) sind kein Nebenschauplatz, sondern Phase-1-Pflicht.

### 2.3 Ist-Zustand OrientOS/Osum (Ausgangspunkt, alles [belegt-repo])

| Bereich | Stand |
|---|---|
| Umfang | 10.187 Dateien, 873.171 `.fi`-Zeilen (Kern 669k, lib 144k), 955 Gates |
| Architekturen | x86_64 produktiv. AArch64 in QEMU `virt`: 40 von 55 Modulen kompilieren für `aarch64-none` (`docs/ARCH.md`). RISC-V: nichts |
| Kern-Typ heute | Monolith. Alle Hardware-Treiber im Ring 0, **WM und Kern-GUI im Ring 0** (`kernel/ui`). 324 Dateien in einem Import-Zyklus (`docs/LAYERS.md`) |
| Schichten | ext → std → syslib → framework → kernel → app, Gate `layers` |
| Syscall/IPC-Tempo (QEMU/KVM, gegen Linux 6.12) | getpid 0,095 µs (Linux 0,26), Pipe-RTT 6,6 µs (38,2), futex 4,5 µs (33,5), fork+exec 389 µs (495) |
| Schwächen beim Tempo | create+write+close 4,94×, unlink 4,88×, mkdir 3,54×, rename 3,53×, write 64 MiB 7,37× langsamer als Linux. TCP-Loopback fehlt im Vergleich |
| Sicherheit | SMEP/SMAP, signierte Module (Ed25519), App-Labels, Rechte-Tabelle mit Kernel-Durchsetzung, Datei-Sandbox opt-in. **Kein ASLR** gefunden |
| Treiber-Kompat | `compat/linuxkpi`: 17.023 Shim-Zeilen. i915 305/305 und amdgpu 869/869 Units kompilieren, offen sind 1.239 bzw. 953 Symbole. WLAN iwlwifi/rtw89 als Paket |
| Boot | QEMU-NVMe 2,9 s. HP: Kernel → Taskleiste 10 s, Reboot → Kernel 19 s |
| Apps | Store mit Ed25519-Feed, `.opk`/`.osp`, glibc-Runtime (Debian 13, 105 Pakete) live, Galculator läuft in QEMU |
| Ziele aus der Roadmap | Image ≤ 90 MB, Idle-RAM ≤ 70 MB (r12), Login-Bild ≤ 10 s (r1) |

---
## 3. Gesamtarchitektur

### 3.1 Schichten

```mermaid
flowchart TB
  subgraph U["Userspace (Ring 3 / EL0 / U-mode)"]
    APPS["Apps: native fUi · Linux-ABI · Wine · WASM"]
    RT["Gemeinsame Laufzeiten: runtime-glibc · runtime-wine · runtime-mesa · runtime-ai"]
    SH["Shell-Dienste: compositor · launcher · settingsd · stored · sysextd · netd · audiod · ota"]
    DD["Treiber-Domänen (isoliert): linuxkpi-GPU · linuxkpi-WLAN · USB-Klassen · Fremdtreiber"]
    VMM["VMM (Server/Desktop): virtio-Geräte, 1 Prozess pro VM"]
  end
  subgraph K["Osum-Kern (Ring 0 / EL1 / S-mode)"]
    PERS["Personalities: native Syscalls · Linux-ABI"]
    SVC["Kern-Komponenten in safe Firn: VFS · Netz-Stack · Block · KMS · Scheduler-Policies · Rechte"]
    NDRV["Native Hot-Path-Treiber: NVMe · AHCI · virtio · xHCI/HID · Display/Blit · IOMMU"]
    CORE["Kern-Unterbau (unsafe, klein, Ratsche): Seitentabellen · Kontextwechsel · Interrupts · Capability-Tabelle · IPC-Fastpath · Allokator"]
    HV["Hypervisor-Modul (VT-x/SVM/EL2/H-Ext), optional"]
  end
  subgraph F["Firmware / Boot"]
    FW["UEFI / Device Tree / ACPI · Secure Boot · TPM"]
    BL["osboot (signiert, A/B)"]
  end
  APPS --> RT --> PERS
  SH --> PERS
  DD -->|"IPC + Shared-Memory-Ringe + DMA via IOMMU"| SVC
  VMM --> HV
  PERS --> SVC --> NDRV --> CORE
  SVC --> CORE
  BL --> CORE
  FW --> BL
```

### 3.2 Komponenten und Schnittstellen (verbindlich)

| Schnittstelle | Form | Stabilität | Wer nutzt sie |
|---|---|---|---|
| **Native Syscall-ABI** | ~64 Syscalls, Handle-basiert (siehe A.4) | stabil ab v1.0, nur additiv | fUi-Apps, Dienste, Laufzeiten |
| **Linux-ABI** | x86_64/aarch64/riscv64-Linux-Nummern | „was Linux tut“ (Testsuite LTP-Teilmenge) | glibc-Runtime, Wine, Fremd-Binaries |
| **IPC** | `call/reply` mit 4–8 Register-Worten + `ring` (Shared-Memory SQ/CQ) | stabil | alle Dienste, Treiber-Domänen |
| **Treiber-ABI (native)** | `.omod` mit Ed25519-Signatur, `driver.inf` (`tier=`, `requires=`) | versioniert, 2 Versionen parallel | native Treiber |
| **Treiber-Domänen-Protokoll** | IPC-Kanal + DMA-Puffer-Capabilities | stabil | linuxkpi-Pakete, Fremdtreiber |
| **Display-API** | KMS-artig: Planes, atomare Commits, Fences | stabil | Compositor (einziger Master) |
| **GPU-API** | DRM-uAPI (Linux-kompatibel) über die Treiber-Domäne | „was Linux tut“ | Mesa |
| **Action-Bus** | benannte Aktionen + Rechte (`docs/ACTION-BUS.md` [belegt-repo]) | stabil | Apps, Settings, Suche, sysextd |
| **Paket/Manifest** | `INFO` (manifest v2), `perm=`, `sandbox=`, `search=`, `needs=` | versioniert | Store, SDK |

### 3.3 Prinzipien (Regeln, keine Wünsche)

1. **Policy raus aus Ring 0.** Der Kern liefert Mechanismen. UI, WM, Update-Logik und Netz-Konfiguration sind Dienste.
2. **Ein Weg pro Aufgabe.** Ein Dateityp-Register, ein Rechte-Modell, ein Suchprotokoll, ein Paketformat. Heute gibt es dafür schon Registries (sysext, search-providers, filetype) [belegt-repo].
3. **Profil = Build-Konfiguration**, nicht Code-Gabelung. Eine Datei `profiles/<name>.toml` legt Komponenten, Treiber, Limits und Budgets fest. Die CI baut alle vier Profile auf jedem Commit.
4. **Jede Zahl hat eine Ratsche.** Das gilt fürs Tempo (wie `speedcmp`) und für die Größe (Image, RAM, Zeilen `unsafe`).

---

## 4. Themenblöcke A–R

### A. Kernel

#### A.1 ADR-A1: Kern-Typ

**Problem:** Der Kern soll gleichzeitig schnell (wenige Grenzübergänge), sicher (Fremdtreiber isoliert) und klein (Embedded) sein.

| Option | Speed | Footprint | Universalität | Sicherheit | Aufwand | Risiko |
|---|---|---|---|---|---|---|
| A. Monolith (heute) | 5 | 3 | 4 | 1 | 1 (vorhanden) | Fremdtreiber im Ring 0 |
| B. Reiner Mikrokern (seL4/Zircon-Stil) | 2–3 (IPC-Häufigkeit, HongMeng ×70) | 4 | 3 | 5 | 5 (Neubau) | Leistung + Aufwand |
| **C. Framekernel-Hybrid + Treiber-Domänen** | 4–5 | 4 | 5 | 4 | 3 (Umbau schrittweise) | Disziplin beim unsafe-Unterbau |
| D. Unikernel | 5 (Einzel-App) | 5 | 1 | 2 | 3 | kein Mehrbenutzer |

(5 = am besten, Aufwand 5 = am größten)

**Entscheidung: C.**
- Der Kern-Unterbau (`kernel/core/`) ist der einzige Ort mit `unsafe` und Inline-Assembly. Er enthält Seitentabellen, Kontextwechsel, Trap-Einstieg, IOMMU-Programmierung, Capability-Tabelle, IPC-Fastpath, Frame- und Slab-Allokator. **Ziel: ≤ 25.000 Zeilen.** [offen: heute nicht gemessen, Messwerkzeug `tools/audit` erweitern]
- Kern-Komponenten in safe Firn (VFS, Netz, Block, Scheduler-Policies) teilen den Adressraum, haben **keinen** Zugriff auf rohe Zeiger und kommunizieren über typisierte Funktionsaufrufe. Das ist der Framekernel-Gedanke von Asterinas [belegt-web].
- **Treiber-Domänen** sind Prozesse mit eigenem Adressraum. Sie bekommen MMIO-Fenster und DMA nur über IOMMU-Capabilities, und IRQs kommen als Benachrichtigungen. Pflicht für `tier=compat` (linuxkpi) und alle nicht-signierten Fremdtreiber.
- WM und Kern-GUI (`kernel/ui`) wandern in einen Userspace-Dienst (Block G).

**Revidieren wenn:** Der Domänen-Übergang kostet bei GPU-Submit oder WLAN-RX mehr als 10 % Durchsatz gegenüber In-Kern (messen mit `lkpi80211`-Gate und GPU-Submit-Benchmark). Dann ist eine **signierte Fast-Path-Ausnahme** erlaubt: Ein Treiber darf in den Kern, wenn er ≥ 6 Monate fehlerfrei in der Domäne lief.

#### A.2 ADR-A2: Scheduling

**Problem:** Desktop-Interaktivität, Echtzeit (Embedded/Audio), big.LITTLE/Intel-Hybrid und NUMA-Server müssen mit einem Scheduler-Kern laufen.

| Option | Bewertung |
|---|---|
| A. Ein globaler Fair-Scheduler (CFS-artig) | einfach, aber kein harter RT und kein Energiebewusstsein |
| **B. Klassen-Scheduler: RT (fixe Priorität + optional EDF) > Interaktiv (EEVDF-artig mit Latenz-Nice) > Batch > Idle, pro Kern eine Runqueue, Platzierung über ein Kapazitätsmodell** | entspricht dem Stand von Linux (EEVDF + EAS + sched_ext-Idee), deckt alle Profile ab |
| C. Steckbare Policies in BPF-artiger VM (sched_ext) | flexibel, aber große Angriffsfläche |

**Entscheidung: B**, mit einer **Policy-Schnittstelle im Kern** (Firn-Trait), aber nicht ladbar zur Laufzeit. Policies werden zur Build-Zeit pro Profil gewählt.
- **Datenstrukturen:** pro CPU `RunQueue { rt: [BitmapQueue; 100], fair: AugRbTree<vdeadline>, batch: Fifo, idle }`. Das Kapazitätsmodell kommt aus ACPI CPPC / DT `capacity-dmips-mhz` und Intel Thread Director (HFI-Tabelle) [Annahme: HFI-Verfügbarkeit auf HP/Surface prüfen].
- **Hybrid-CPUs:** Interaktiv-Threads im Vordergrund (Compositor, fokussierte App, Audio) laufen bevorzugt auf P-Kernen, Hintergrund auf E-Kernen. Das Signal dafür kommt vom Compositor („focus boost“) über einen Syscall `sched_hint(handle, HINT_FOREGROUND)`.
- **NUMA:** Speicher wird nach First-Touch zugeordnet, Threads hängen weich an ihrem Knoten, ein Balancer läuft alle 4 ms innerhalb und alle 64 ms zwischen Knoten [Annahme, Startwerte, tunen].
- **Echtzeit:** Die RT-Klasse hat Prioritätsvererbung auf allen Kern-Mutexen (die Basis existiert: futex-PI ist Linux-ABI-Pflicht). Ziel-Worst-Case-Latenz siehe Kapitel 6.
- **Revidieren wenn:** Der interaktive Frame-Jitter bei 120 Hz ist unter Last > 2 ms p99.

#### A.3 Speicherverwaltung

- **Physisch:** Buddy-Allokator pro NUMA-Knoten, darüber Slab/„magazines“ pro CPU (Bonwick-Stil). Huge Pages (2 MiB) für den Kern-Direct-Map und auf Anfrage für Apps (`madvise`-Äquivalent).
- **Virtuell:** VMA-Tabelle als B-Baum pro Adressraum (ersetzt die festen Tabellen: Roadmap r17/r22 nennt heute feste Limits wie `USHM_MAX 100`, `MAX_OPEN 1024` [belegt-repo]). Seiten-Cache vereint mit dem Dateisystem-Cache.
- **Speicherdruck:** PSI-artige Signale (existieren als `/proc/pressure` [belegt-repo, live am Surface gesehen]). Ein komprimierter RAM-Swap (zram-artig, LZ4/Zstd) ist auf Mobile/Desktop Standard, auf dem Server optional. Ein Low-Memory-Killer im Userspace (Android lmkd-Muster) entscheidet nach Vordergrund/Hintergrund.
- **ASLR + W^X:** Pflicht für alle Profile außer Osum-µ. Heute fehlt ASLR [belegt-repo: Research-Doc]. Dazu KASLR für den Kern.
- **Sicherheitsfeatures je nach Hardware:** SMEP/SMAP (vorhanden), CET-Shadow-Stack (x86) und PAC/BTI (ARMv8.3+/8.5+) dort, wo es die CPU kann. MTE auf ARMv8.5+ im Debug-Profil.

#### A.4 IPC-Design und Syscall-ABI

**ADR-A3: IPC**

| Option | Latenz | Durchsatz | Sicherheit |
|---|---|---|---|
| A. Nur Pipes/Sockets (POSIX) | hoch (Linux Pipe-RTT 38 µs in QEMU [belegt-repo]) | gut | Pfad-basiert |
| **B. Synchrones `call/reply` mit Register-Übergabe + Shared-Memory-Ringe für Bulk + asynchrone Benachrichtigungen (Bitmasken)** | seL4-Klasse | sehr gut | Capability-basiert |
| C. Binder-artig (Kern kopiert Pakete, Referenzzählung) | mittel (VTS-Beispiel ~70 µs RTT [belegt-web, alt]) | mittel | gut |

**Entscheidung: B.**
- `ipc_call(ep_handle, msg: [u64; 6]) -> [u64; 6]`. Der Fastpath gilt, wenn das Ziel blockiert wartet und dieselbe CPU frei ist: Kontextwechsel ohne Scheduler-Durchlauf („direct switch“, seL4-Prinzip).
- Für Bulk: Ein `ring_create(size)` liefert SQ/CQ in Shared Memory plus Benachrichtigungs-Capability. **Kein Kern-Thread pollt** (kein SQPOLL). Die Prüfung der Rechte passiert beim Anlegen, nicht pro Eintrag. Pro Eintrag prüft der Kern nur, ob der Handle im Ring-Kontext gültig ist (Bounds-Check auf die Handle-Tabelle).
- Linux-Pipes/Sockets/futex bleiben als Linux-ABI auf denselben Primitiven.
- **Budget:** `ipc_call` Round-Trip ≤ 1,0 µs auf x86 Bare-Metal (Ziel ≈ 2.000 Zyklen bei 2 GHz, also ~2× seL4 mit MCS [belegt-web]). Kontextwechsel Thread-zu-Thread ≤ 0,5 µs.

**Native Syscall-Satz (Ziel ~64, Gruppen):**

| Gruppe | Syscalls (Auswahl) |
|---|---|
| Handles | `handle_close`, `handle_dup(rights_mask)`, `handle_info` |
| Speicher | `vmo_create`, `vmo_map`, `vmo_unmap`, `vmo_protect`, `vmo_commit` |
| Threads/Prozesse | `proc_spawn(image_vmo, caps[])`, `thread_create`, `thread_exit`, `wait_any(handles[], deadline)` |
| IPC | `ep_create`, `ipc_call`, `ipc_reply_recv`, `notify`, `ring_create`, `ring_enter(min_complete)` |
| Zeit | `clock_read` (vDSO), `timer_create`, `sched_hint` |
| Geräte (nur Treiber-Domänen) | `mmio_map(dev_cap)`, `dma_alloc(dev_cap)`, `irq_bind(dev_cap, notif)` |
| Dateien/Netz | über Ringe an VFS/Netz-Komponente, plus synchrone Kurzformen `open/read/write/stat` für die Linux-Personality |

**Datenstruktur Capability (Kern):**
```text
struct Cap {            // 32 B, in einer Tabelle pro Prozess (Radix, 2 Ebenen)
  object: ObjRef,       // Zeiger auf Kernobjekt + Generationszähler
  rights: u32,          // READ|WRITE|EXEC|MAP|DUP|TRANSFER|SIGNAL|WAIT|...
  badge:  u64,          // vom Ersteller gesetzt, identifiziert den Client beim Server
  flags:  u32,          // INHERIT_ON_SPAWN, REVOKED
}
```

#### A.5 SMP und Locking

- Regeln: Pro-CPU-Daten vor globalen Sperren. Lese-lastige Tabellen nutzen RCU-artige Epochen (Handle-Tabelle, Routing-Tabelle). Kurze Spinlocks nur im Unterbau mit IRQ-Sperre. Sonst schlafende Mutexe mit Prioritätsvererbung.
- **Sperr-Ordnung als Daten**: eine Datei `kernel/core/lockorder.tsv` mit Rängen, Prüfung im Debug-Build (lockdep-Prinzip). Die Lock-Reihenfolge-Prüfung ist gleichzeitig ein Gate.
- Bekannte Altlast: Barriereloser SMP-Handshake in `smp.fi` (ARCH.md §7.4 [belegt-repo]) muss vor RISC-V/ARM-Hardware geschlossen sein.

#### A.6 Offene Fragen A
- [offen] Wie viele Zeilen hat der heutige „unsafe“-Anteil (Inline-asm + rohe Zeiger) wirklich? Messung ist Voraussetzung für das ≤ 25k-Ziel.
- [offen] Kann Firn Ownership und Aliasing für Kern-Komponenten erzwingen (Borrow-artig), oder nur Bounds-Checks? Davon hängt ab, wie stark „safe Firn“ wirklich schützt (siehe B.1).

---

### B. Sprache und Sicherheit

#### B.1 ADR-B1: Implementierungssprache

| Kriterium | **Firn** | Rust | C | Zig | C++ |
|---|---|---|---|---|---|
| Laufzeit-Tempo | 1,20× gcc -O2 (fast), 1,29× (safe), Geomean 20 Tests [belegt-repo] | ≈ C [Annahme, allgemein] | Referenz | ≈ C [Annahme] | ≈ C |
| Compile-Zeit | sehr schnell (49,6k Zeilen in 7,5 s, Selbstbau) [belegt-repo] | langsam (103k Zeilen in 35 s Wand / 166 s CPU) [belegt-repo] | schnell | schnell | langsam |
| Speichersicherheit | Bounds-Checks im safe-Profil [belegt-repo]. Lebensdauer/Aliasing **[offen]** | Borrow-Checker, belegt wirksam (Android 1000×) [belegt-web] | keine | optionale Checks | keine |
| Verifikation | keine Werkzeuge | Verus (Atmosphere, SOSP'25) [belegt-web] | Frama-C, seL4-Isabelle | keine | wenig |
| Ökosystem/Hiring | 1 Projekt | groß, wächst im Linux-Kern (Nova, Tyr) [belegt-web] | maximal | klein | groß |
| Kontrolle über Sprache | **voll** (Profile kernel/app, `#[arch]`, Freestanding-Targets eigenständig erweitert [belegt-repo: ARCH.md]) | keine | keine | keine | keine |
| Bus-Faktor | **kritisch** | gering | gering | mittel | gering |
| Bestand im Projekt | 873k Zeilen | 0 | compat/linuxkpi-Shim | 0 | 0 |

**Entscheidung:** Firn bleibt die Hauptsprache, **mit vier verbindlichen Auflagen**:
1. **Safe-Standard:** Jedes Modul außerhalb `kernel/core/` und `compat/` kompiliert im `safe`-Profil. Gemessen wird der Anteil der `unsafe`-Zeilen, die Ratsche läuft nur nach unten.
2. **Sprachspezifikation** für Speicher- und Nebenläufigkeitsmodell (atomics, `stlr`/`ldar`-Abbildung ist schon da [belegt-repo]), dazu ein Compiler-Fuzzer (Csmith-artig, differentiell gegen gcc).
3. **Fremdsprachen-Zonen:** C nur in `compat/` (linuxkpi, Mesa-Glue). Rust ist **erlaubt** für ein einziges Ziel: einen verifizierten IPC- und Capability-Kern (siehe P.3), falls die Firn-Verifikation nicht kommt.
4. **Bus-Faktor-Plan:** Der Compiler (firnc0 in Rust, firnc1 selbstgehostet [belegt-repo]) bekommt Releases mit gepinnten Versionen (gibt es schon: `firnpin`), dazu eine Bootstrap-Kette, die ohne den Owner reproduzierbar ist.

**Revidieren wenn:** (a) safe-Overhead > 1,35× im Kern-Benchmark-Mix, (b) nach 12 Monaten fallen > 30 % der Sicherheitsfehler in die Klasse „use-after-free/data race“ (Firn schützt dann nicht ausreichend), (c) der Compiler blockiert zwei Quartale in Folge Plattform-Ziele (RISC-V).

#### B.2 Capability-Modell und Rechte

```mermaid
flowchart LR
  Kern["Kern: Capability-Tabelle pro Prozess"] -->|"Handles mit Rechte-Bits"| Proc["Prozess"]
  Proc -->|"Manifest perm= (Obergrenze)"| Policy["apprights (Kern-Tabelle, Default-Deny)"]
  Policy -->|"Grant-Dialog (System-eigen, unfälschbar)"| User["Nutzer"]
  Proc -->|"Namespace: /data/<app> + Portal-Grants"| VFS["VFS-Komponente"]
  Proc -->|"Action-Bus-Rechte settings.<area>.write"| Bus["Broker"]
```

- **Zwei Ebenen:** (1) Kern-Capabilities für Objekte (Speicher, Endpunkte, Geräte), (2) App-Rechte für Nutzer-Ressourcen (Mikro, Netz, Dateien, Zwischenablage). Ebene 2 existiert und ist kern-durchgesetzt [belegt-repo: APP-RECHTE-ENERGIE.md §9].
- **Dateien:** Jeder App-Prozess startet in einem Namespace mit `/data/<app>`, Lesezugriff auf `/system` (read-only) und **Portal-Grants** pro Ordner oder Datei (Steam-Bibliothek auf D:). Design existiert [belegt-repo: DRIVERS-SANDBOX-SEARCH-2026-12.md, r1851].
- **Standard:** `sandbox=files` ist Default für alle Pakete. Abweichungen gibt es nur mit Store-Begründung.

#### B.3 Boot-Kette, Verschlüsselung, Supply Chain

| Glied | Mechanismus |
|---|---|
| Firmware | UEFI Secure Boot (Shim-artiger eigener Key + MOK-ähnliches Enrollment), auf ARM-Embedded verified U-Boot/TF-A |
| Bootloader | `osboot` signiert, A/B, Rollback-Zähler im TPM-NV-Index |
| Kern | Ed25519-signiert, Hash im TPM PCR 8 gemessen |
| System-Image | read-only, Hash-Baum (verity), Root-Hash in der signierten Kern-Cmdline, Prüfung **on-demand pro Block** (ChromeOS-Lektion [belegt-web]) |
| Daten | Volume-Schlüssel versiegelt im TPM an PCR 7+8+Image-Root-Hash, Fallback auf Passphrase. Heute gibt es `docs/CRYPT-BOOT.md` [belegt-repo] |
| Module/Treiber | Ed25519 + `tier=` im signierten Manifest [belegt-repo: DRIVER-TIERS.md] |
| Store-Pakete | Ed25519-signierter Feed + Paket-SHA-256 [belegt-repo: verify_feed] |
| Supply Chain | Reproduzierbare Builds (ein Image wird zweimal gebaut und per Hash verglichen), SBOM (SPDX) pro Image, Linux-Quellen hash-gepinnt (`compat/linuxkpi/sources.tsv` [belegt-repo]), Signier-Key in HSM/YubiKey, zwei Personen für Release-Signaturen sobald es Team gibt |

---

### C. Boot und Firmware

#### C.1 Ablauf

```mermaid
sequenceDiagram
  participant FW as UEFI/DT-Firmware
  participant BL as osboot (A/B)
  participant K as Osum-Kern
  participant I as init
  participant C as Compositor
  FW->>BL: Secure Boot prüft Signatur
  BL->>BL: Slot wählen (tries_left, successful)
  BL->>K: Kern + initrd laden (Animation läuft im BL)
  K->>K: Frühe Konsole/Framebuffer-Übernahme (Splash pixelgenau weiter)
  K->>K: Speicher, IOMMU, SMP, Timer, NVMe
  K->>I: /system mounten (verity on-demand)
  I->>C: Compositor + Login parallel zu Netz/Audio
  C-->>I: erstes Bild (Login)
  I->>BL: nach 60 s stabil: Slot "successful"
```

#### C.2 Entscheidungen
- **x86:** UEFI only (kein BIOS-Boot im Produkt). ACPI über einen eigenen AML-Interpreter (existiert [belegt-repo: kernel/acpi]).
- **ARM64/RISC-V:** UEFI (EBBR) dort, wo es die Firmware hat, sonst Device Tree über U-Boot/OpenSBI. ARM-Server: SBSA/ACPI.
- **Parallelisierung:** Treiber-Init nach Abhängigkeitsgraph, nicht sequenziell. NVMe und Display zuerst, USB-Enumeration asynchron, WLAN nach dem ersten Bild.
- **Boot-Animation:** Ein durchgehender Splash vom Bootloader bis zum Login (heute zwei getrennte, Worker gebaut [belegt-repo, Bericht 17.12.]).
- **Suspend/Resume:** s2idle (S0ix) als Standard auf modernen Laptops, S3 wo vorhanden. Ein Watchdog-Tick im Schlaf ist Pflicht. Grund: Surface-Hänger, Ursache war ein fehlender Timer im Schlaf [belegt-repo, Bericht 17.12.]. Resume-Ziel: Bild ≤ 500 ms nach Deckel auf.

#### C.3 Boot-Budgets (Kapitel 6 hat alle Profile)
- Desktop/Laptop NVMe: Firmware-Ende → Kern-Start ≤ 300 ms, Kern → Login-Bild ≤ 1,5 s, Einschalten → Login ≤ 5 s (Firmware-abhängig). Heute: HP Kernel → Taskleiste 10 s [belegt-repo].

---

### D. Treiber (größtes Risiko)

#### D.1 ADR-D1: Treiber-Strategie

| Option | Breite | Aufwand | Sicherheit | Tempo |
|---|---|---|---|---|
| A. Alles selbst schreiben | gering (Serenity/Haiku-Problem) | riesig | gut | gut |
| B. Linux-Kern als Bibliothek (LKL) oder Linux in Treiber-VM | sehr groß | mittel | gut (VM) | mäßig (VM-Grenze), RAM-Kosten pro VM |
| **C. Eigenes Modell + linuxkpi-Neubau aus Quellen in Treiber-Domänen (FreeBSD/Genode-Muster)** | groß | mittel–hoch, dauerhaft | gut (Domäne + IOMMU) | gut |
| D. NetBSD-Rump-Kernel-Treiber | mittel (NetBSD-Breite) [belegt-web] | mittel | gut | gut |

**Entscheidung: C**, ergänzt durch eine **Treiber-VM als Notausgang** (B) für Einzelfälle ohne Quellcode-Weg. Die Begründung ist belegt: Genode nutzt Linux 6.12/6.18-Treiber als Sandbox-Komponenten für i915-Display, WLAN, USB und Audio [belegt-web], FreeBSD liefert amdgpu/i915 per LinuxKPI [belegt-web], und unser Shim kompiliert schon alle i915/amdgpu-Units [belegt-repo].

**Regeln:**
1. Linux-Quellen werden nie verändert, Fixes gehen in den Shim (Regel existiert [belegt-repo: LINUXKPI-PLAN §2]).
2. **Pro Linux-LTS ein Shim-Stand**, max. 2 parallel. Der Build-Farm baut jeden Treiber gegen jede gepinnte Version.
3. **Native Treiber für die Hot-Path-Klassen** schreiben wir selbst: NVMe, AHCI, xHCI + HID, virtio-*, Intel-Display/Blit, IOMMU, ACPI-EC, I2C-HID, Akku. Alles andere zuerst per linuxkpi.
4. **Native-Only-Profil** ist ein Build-Schalter, belegt durch ein Gate (`DRIVER_TIERS=native` [belegt-repo]). Es gibt 9 bekannte Namenslecks [belegt-repo: r1850], die bis Phase 1 bei 0 sein müssen.
5. **Automatische Zuordnung:** Hardware-Inventar (PCI/USB/ACPI-IDs) → Katalog → signiertes Paket. Beim ersten Start oder im Installer gibt es ein Angebot mit Einwilligung (r1820).

```mermaid
flowchart LR
  HW["Hardware-Inventar (pci/usb/acpi IDs)"] --> CAT["drvcatalog (Store)"]
  CAT -->|"native vorhanden"| N[".omod tier=native"]
  CAT -->|"nur Linux"| L["lkpi-<treiber> Paket (aus Quellen gebaut, signiert)"]
  CAT -->|"nichts"| R["Meldung + Hardware-Report (opt-in)"]
  L --> DOM["Treiber-Domäne: eigener Adressraum + IOMMU + IRQ-Notifications"]
  N --> KERN["Kern"]
```

#### D.2 ADR-D2: GPU

| Option | 3D-Leistung | Aufwand | Breite |
|---|---|---|---|
| A. Eigener 3D-Treiber pro GPU (heute E4d Intel Gen12) | gering, Jahre pro Familie | sehr hoch | 1 Familie |
| **B. Linux-DRM (i915/xe/amdgpu/nouveau) per linuxkpi in Domäne + Mesa (anv/radv/NVK, Zink für GL)** | Linux-Niveau [Annahme, abhängig vom Shim-Overhead] | hoch, aber einmalig pro Schicht | alle offenen Treiber |
| C. Nur Software (llvmpipe-artig) | sehr gering | gering | alle |

**Entscheidung: B** für 3D, Compute und Video. Unser eigener Intel-Code bleibt für Display, Blit und Compositor-Pfad. Diese Wege sind belegt stabil: Surface ohne Fehler, HP 14,2 h Soak mit 0 Hängern [belegt-repo, 17.12.]. Die Native-Render-Einheit E4d ist Forschungsbudget, kein Produktpfad. **Das ist eine Owner-Entscheidung (r1831) und steht in Kapitel 10.**
- NVIDIA: zuerst Route A (nouveau + GSP + NVK), danach optional die offenen NVIDIA-Kernmodule + geschlossene Userspace-Bibliotheken über die Linux-ABI [belegt-repo: DRIVERS-SANDBOX-SEARCH-2026-12.md]. Nova (Rust) beobachten, weil es Nouveau ablösen soll [belegt-web].
- Mesa läuft als `runtime-mesa` gegen die DRM-uAPI über die glibc-Runtime.

#### D.3 Hardware-Priorität (nach Nutzwert × Verbreitung [Annahme])

| Prio | Klasse | Weg | Abnahme |
|---|---|---|---|
| 1 | NVMe, AHCI | nativ (vorhanden) | Metadaten-Tempo ≤ 1,5× Linux (heute bis 4,9×) |
| 1 | USB xHCI + HID + Touchpad (I2C-HID) | nativ (vorhanden) | 24 h ohne Eingabeverlust |
| 1 | Display (Intel Gen9–12, AMD DCN, generisch GOP/EFI-FB) | nativ Intel, AMD per linuxkpi | Modeset + Hotplug + Vsync |
| 1 | WLAN Intel (iwlwifi), Realtek (rtw89), MediaTek (mt76) | linuxkpi | 100 MiB ohne Verlust, Reconnect nach Standby |
| 2 | GPU 3D Intel/AMD | linuxkpi + Mesa | vkcube + Firefox WebRender-GPU |
| 2 | Audio HDA + SOF (Intel-Laptops) | nativ HDA, SOF per linuxkpi | Wiedergabe + Mikro + Klinke-Umschaltung |
| 2 | Bluetooth (USB-BT, HCI) | nativer HCI-Host, Firmware-Loader per Paket | Maus/Tastatur/Kopfhörer A2DP |
| 3 | Kamera (UVC; Intel IPU6 sehr schwer) | UVC nativ, IPU6 ausgeklammert | Videokonferenz mit UVC |
| 3 | Sensoren (ISH, Akku, Licht) | nativ ACPI / linuxkpi | Auto-Rotation, Helligkeit |
| 3 | NPU (Intel ivpu, AMD XDNA) | linuxkpi | ein Modell läuft |
| 4 | Fingerprint, Thunderbolt-Docks, Drucker (IPP Everywhere, treiberlos) | Userspace / linuxkpi | — |

---

### E. Speicher und Dateisystem

#### E.1 ADR-E1: Dateisysteme

| Option | Tempo | Features | Aufwand |
|---|---|---|---|
| A. Eigenes FS weiter wie heute | Metadaten 3,5–4,9× langsamer als Linux [belegt-repo] | einfach | mittel |
| B. ext4/F2FS-kompatibel neu implementieren | bekannt gut | Journaling, keine Snapshots (ext4) | hoch |
| **C. Zweigeteilt: `/system` = read-only komprimiertes Image (EROFS-artig) + verity · `/data` = eigenes CoW-FS (B-Baum, Extents, Checksummen, Snapshots, Kompression, Verschlüsselung pro Datei-Schlüssel)** | Image: maximal (nur lesen). Daten: CoW-Kosten, kompensiert durch Log-Struktur | Snapshots für Updates, Backups, VMs | hoch |
| D. Fremd-FS per linuxkpi (btrfs/ext4 im Shim) | Linux-Niveau | alles | mittel, aber riesige Angriffsfläche im Ring 0 oder langsam in der Domäne |

**Entscheidung: C.** Fremd-FS (ext4, NTFS, exFAT, FAT, btrfs nur lesend) kommt als **Userspace-Treiber** über ein FUSE-artiges Protokoll auf Ringen. Für Dual-Boot und USB-Sticks reicht das, Tempo ist dort zweitrangig.

**CoW-FS „ofs2“ (Kern-Komponente, safe Firn):**
- Struktur: Superblock-Paar (A/B) → Wurzel eines Copy-on-Write-B+-Baums (Schlüssel `(inode, typ, offset)`) → Extents. Checksumme (xxh3/BLAKE3) pro Block, Kompression Zstd/LZ4 pro Extent, Snapshots als Wurzel-Klone mit Referenzzählern.
- Metadaten-Tempo: Verzeichnisse als B+-Baum mit Hash-Index. **Batching von Metadaten-Updates in Transaktionen pro 5 s oder pro fsync** (Log-Struktur), damit create/unlink nicht jeweils synchron schreiben. Das adressiert die gemessenen 4,9× direkt.
- Verschlüsselung: AES-256-XTS oder Adiantum (für CPUs ohne AES-NI) pro Datei-Schlüssel, abgeleitet aus Nutzer-Schlüssel + TPM (fscrypt-Prinzip).
- I/O-Pfad: VFS → Seiten-Cache → ofs2 → Block-Schicht mit Multi-Queue (pro CPU eine Hardware-Queue bei NVMe) → NVMe-Treiber. Ringe direkt bis zur NVMe-Queue für Apps mit Direkt-I/O (Server-Profil).

#### E.2 Offene Fragen E
- [offen] Selbstbau vs. Port von bcachefs/btrfs-Ideen (Lizenz GPL-2.0 ist kompatibel). Der Aufwand für ein CoW-FS auf Produktionsniveau wird mit **≥ 24 Personenmonaten** geschätzt [Annahme, Erfahrungswert aus btrfs/bcachefs-Historie, Jahre bis stabil].

---

### F. Netzwerk

- **Stack:** Eigener TCP/IP-Stack existiert [belegt-repo: kernel/net]. **TCP-Loopback fehlt im Vergleichstest** [belegt-repo: speedcmp „unsupported“], das ist eine Phase-1-Lücke.
- **Zero-Copy:** RX-Puffer werden per Ring direkt an den Empfänger gemappt (Seiten-Flip bei großen Paketen ≥ 4 KiB), TX per `sendfile`/Ring mit Referenz auf Seiten-Cache-Seiten. Treiber-Queues gibt es pro CPU (RSS).
- **QUIC/TLS:** im Userspace als Bibliothek (QUIC braucht Anwendungs-Kontrolle). TLS 1.3 existiert (lib/tls [belegt-repo]). Kern-TLS-Offload erst im Server-Profil Phase 3.
- **WLAN:** linuxkpi-Treiber + eigener Supplicant (WPA2/3, Enterprise PEAP/TTLS mit Auto-Methode und Trust-on-first-use, seit 17.12. in main [belegt-repo]).
- **VPN:** WireGuard nativ (existiert: `kernel/net/wg.fi` [belegt-repo]), OpenVPN/IPsec nur als App.
- **Firewall:** Pro-App-Netzansicht (`netview`: real/filtered/faked/none [belegt-repo]) + Paketfilter mit Tabellen in einer kleinen, verifizierbaren Regel-Sprache (nftables-Untermenge). Kein BPF-JIT im Kern (Angriffsfläche).
- **Budget:** TCP-Loopback 1 B RTT ≤ Linux, 10-GbE Line-Rate mit ≤ 2 Kernen (Server-Profil).

---

### G. Grafik und UI

#### G.1 ADR-G1: Compositor-Ort

| Option | Latenz | Sicherheit | Aufwand |
|---|---|---|---|
| A. WM/Compositor im Kern (heute) | gut | schlecht (34.759 Zeilen UI-Code im Ring 0 [belegt-repo]) | 0 |
| **B. Userspace-Compositor, einziger KMS-Master, Echtzeit-Priorität, Planes für Cursor/Video** | gleich gut bei richtiger Priorität [Annahme, Wayland-Compositoren erreichen 1-Frame-Latenz] | gut | hoch (Umzug) |

**Entscheidung: B.** Migration in Etappen: erst Kern-GUI (Notfall-Konsole bleibt im Kern, ≤ 3k Zeilen), dann WM + Compositor als Prozess `compositor` mit RT-Priorität.

#### G.2 Protokolle und Pipeline

```mermaid
flowchart LR
  App1["fUi-App"] -->|"fUi-Protokoll: Szenen-Deltas + Shared Buffer"| COMP["compositor"]
  App2["Linux/Wayland-App (Firefox)"] -->|"Wayland (wayd-Code)"| COMP
  App3["Wine/X11-App"] -->|"XWayland-Äquivalent (xremote)"| COMP
  COMP -->|"atomarer KMS-Commit: Primary + Cursor-Plane + Overlay"| KMS["Kern: Display-API"]
  COMP -->|"Vulkan/GL"| MESA["Mesa → GPU-Domäne"]
  INPUT["HID/Touch (Kern)"] -->|"Events mit Zeitstempel"| COMP
```

- **Cursor auf eigener Hardware-Plane** standardmäßig (heute Software-Cursor, `hw_cursor=0` [belegt-repo, live]). Das entkoppelt den Maus-Lag von der Frame-Last.
- **Frame-Timing:** Der Compositor plant auf `vblank − (render_estimate + 1 ms)`, VRR wo verfügbar. Apps bekommen `frame_callback` mit dem Ziel-Präsentationszeitpunkt.
- **Rendering:** fUi rendert über Vulkan (Mesa) wenn die GPU-Domäne da ist, sonst über den CPU-Rasterizer (vorhanden). Fonts: eigener Shaper + Rasterizer (firnfont existiert [Annahme: Tag `firnfont` im Gedächtnis]). HarfBuzz-kompatibles Shaping für komplexe Schriften ist Pflicht für i18n (Arabisch, Devanagari).
- **Eine UI für Touch und Desktop:** fUi mit Größenklassen (compact/medium/expanded) und Eingabemodus (Zeiger/Touch) als Umgebungswerte. Layout-Regeln reagieren darauf, es gibt keine zweite UI.
- **Barrierefreiheit:** Ein Accessibility-Baum pro Fenster (Rollen, Namen, Zustände, Aktionen) über den Action-Bus, Screenreader als Dienst, Tastatur-Navigation überall. Hoher Kontrast und Skalierung gehören zum Theme-System.
- **i18n:** Locale-Dateien existieren (en/de) [belegt-repo]. Dazu kommen ICU-artige Regeln für Plural/Datum/Zahl als Bibliothek, BiDi im Text-Layout und IME-Protokoll (Text-Input v3-artig).

#### G.3 Budgets
- 120 Hz: Compositor-CPU-Zeit ≤ 2 ms pro Frame p99, Input → Photon ≤ 2 Frames (≤ 16,7 ms bei 120 Hz) für native Apps, ≤ 3 Frames für Wayland-Apps.
- Heute: Compose-Worst-Frame 15,3 ms am Surface [belegt-repo, Kennzahl]. Es gibt also Arbeit.

---

### H. Audio, Kamera, Medien

- **Audio:** Ein Audio-Server im Userspace (`audiod`, Graph mit Mischern) mit RT-Priorität, Puffer 2× 5 ms im Standard und 2× 1,33 ms (64 Frames @ 48 kHz) im Pro-Modus. Schnittstelle ist PipeWire-kompatibel für Linux-Apps (Protokoll-Adapter), weil Firefox/Chromium sonst eigene Pfade brauchen [Annahme]. HDA nativ, SOF/DSP per linuxkpi.
- **Kamera:** UVC nativ (Bibliothek `lib/uvc` existiert [belegt-repo], Treiber fehlt). Komplexe ISPs (Intel IPU6, Qualcomm) kommen nicht vor Phase 3, weil Linux sie über libcamera + proprietäre Tuning-Daten löst [Annahme].
- **Codecs:** Software über eine FFmpeg-basierte Runtime (`runtime-media`). Hardware-Decode über die VA-API/Vulkan-Video-Pfade von Mesa (H.264/H.265/AV1/VP9) in der GPU-Domäne. **Lizenzfrage H.264/HEVC-Patente** für ausgelieferte Encoder steht in den Owner-Entscheidungen. Decoder über die Hardware des Geräteherstellers sind üblicherweise abgedeckt [Annahme, rechtlich prüfen].

### I. Energie

- **Struktur:** Der Kern liefert Mechanismen: C-States (MWAIT/PSCI), P-States (HWP/CPPC), Gerätezustände (D0–D3cold, Runtime-PM pro Treiber) und s2idle. Die Richtlinien legt ein Dienst `powerd` fest: Profile Leistung / Ausgewogen / Sparen, automatisch „Sparen“ bei 20 % (r7 [belegt-repo]).
- **Tickless:** Im Leerlauf gibt es keinen periodischen Timer, nur den nächsten Deadline-Timer pro CPU. Timer-Coalescing (Schlupf pro Timer, Standard 1 ms Interaktiv, 50 ms Hintergrund).
- **Pflicht pro Treiber:** Runtime-Suspend nach 2 s Inaktivität (USB, Audio, WLAN-Powersave, NVMe APST, Panel-Self-Refresh).
- **Thermik:** ACPI-Zonen (existieren [belegt-repo: thermsim]) + Drosselung über P-State-Obergrenze, zusätzlich Hintergrund-Apps einfrieren.
- **Messung:** Idle-Leistung in mW mit RAPL (x86) bzw. Fuel-Gauge-Rate, 10 min Bildschirm-aus-Leerlauf. Heute am Surface: Bildschirm aus ohne Schlaf ≈ 6,7 W [belegt-repo, live 17.12.]. Idle-CPU 0 % (vorher 25,7 %) [belegt-repo, Kennzahl].
- **Budget:** s2idle ≤ 1 %/h Akkuverlust (Laptop), Bildschirm an, Leerlauf ≤ 3 W auf Intel-Ultrabooks [Annahme, gute Linux-Laptops liegen in diesem Bereich].

### J. App-Modell

| Teil | Entscheidung |
|---|---|
| ABI-Stabilität | Native Syscall-ABI + fUi-Protokoll + Action-Bus sind ab v1.0 nur noch additiv. Prüfung per Gate „ABI-Diff“ (Symbol- und Struktur-Layout-Vergleich gegen den letzten Release). Store-Pakete deklarieren `abi=` (existiert als Arbeitspunkt „Store-Pakete: ABI-Schutz“) |
| Paketformat | `.opk` (signiertes Archiv) → installiert als `.osp`-Bundle (unveränderlich) + `/data/<app>` (veränderlich). Fremdformate (.deb/AppImage) werden auf dem Gerät **in dasselbe Format umgewandelt** [belegt-repo: FOREIGN-APPS.md] |
| Sandbox | Datei-Namespace + Rechte + Netz-View, Standard an. Portale für Datei-Wahl, Kamera, Bildschirmaufnahme |
| Updates | Pro App atomar (neues Bundle daneben, Umschalten, altes bleibt bis zum nächsten erfolgreichen Start) |
| Store | Signierter Feed, Stufen „verifiziert / bekannt / unbekannte Quelle“, Telemetrie nur opt-in |
| SDK | `osdk` (existiert): Projekt-Vorlage, Manifest-Lint, Signieren, Emulator = QEMU-Profil mit Hot-Reload |
| Toolchain | Firn (gepinnt), C/C++ über Clang mit der glibc-Runtime für Fremdcode |
| Debugger | GDB-Remote-Protokoll im Kern (Stub über Netz/seriell) + `odbg` im Userspace (ptrace-Äquivalent über Capabilities). Linux-Apps nutzen gdb über die Linux-ABI |
| Profiler | Sampling über PMU-Interrupts (perf-artig), Ausgabe im Firefox-Profiler- oder perfetto-Format, Trace-Punkte (siehe O) |

### K. Kompatibilität

| Klasse | Ort | Status Phase 1 | Notiz |
|---|---|---|---|
| Native fUi-Apps | nativ | ja | — |
| POSIX/Linux-CLI | Linux-ABI im Kern | ja (134 Tools heute [belegt-repo]) | Lücken: io_uring/userfaultfd/landlock bewusst ENOSYS, futex_waitv geplant (r19) |
| Linux-GUI (GTK/Qt) | Linux-ABI + glibc-Runtime + Wayland | ja (Galculator in QEMU [belegt-repo]) | XWayland-Äquivalent für X11-Apps |
| Steam/Proton | Linux-ABI + glibc + pressure-vessel-Namespaces + Mesa | Phase 2 | braucht r18/r19 + GPU-Domäne |
| Windows-Apps | Wine/Proton als Store-Runtime | 64-Bit einfach: Phase 2. 32-Bit/WoW64: Phase 2–3 | heute 3 von 12 Läufen mit Absturz, 32-Bit fehlt [belegt-repo] |
| Web | Firefox (vorhanden) + Certus (eigene Engine, im Gedächtnis als Projekt) | ja | GPU-WebRender braucht die GPU-Domäne |
| WASM | nativ (`kernel/app/wasm.fi` [belegt-repo]) → Userspace-Runtime | ja | aus dem Kern raus (Block A) |
| Android-Apps | ART + Binder-Kompat in einem Container | **nicht vor Phase 3** | Waydroid-Muster braucht Binder + Android-Bibliotheken, Aufwand ≥ 18 PM [Annahme] |
| Linux-Kernel-Module (.ko) | — | **nie** | keine stabile ABI (Lesson 1) |

### L. Updates

```mermaid
stateDiagram-v2
  [*] --> SlotA_aktiv
  SlotA_aktiv --> Download: Feed neuer (signiert)
  Download --> SlotB_schreiben: Delta (bsdiff/zstd-patch) gegen Slot A
  SlotB_schreiben --> Pruefen: verity-Root + Signatur
  Pruefen --> Reboot_B: tries_left=3
  Reboot_B --> SlotB_bewaehrt: 60 s stabil + Gesundheitscheck
  Reboot_B --> SlotA_aktiv: 3 Fehlstarts → Rollback
  SlotB_bewaehrt --> [*]
```

- System-Image read-only, A/B, Delta-Updates per Block-Diff, Rollback automatisch. Grundlage gibt es: OTA-Feed mit Signatur, Promotion nach Testzeit, `safeauto`/`crashrestart` [belegt-repo].
- Apps aktualisieren sich unabhängig vom System (Regel existiert: „OTA nur System, Apps nur übers Store“ [belegt-repo, Chat-Titel]).
- **Budget:** Delta-Update ≤ 15 % der Image-Größe bei Wochen-Releases, Ausfallzeit = 1 Reboot ≤ 10 s.

### M. Server und Cloud

| Teil | Entscheidung |
|---|---|
| Hypervisor | Kern-Modul `hv` (VT-x/SVM/ARM EL2/RISC-V H-Ext), Typ-1-artig im Osum-Kern (KVM-Modell). `/proc/vmxcaps` existiert [belegt-repo] |
| VMM | eigener schlanker VMM (Firecracker-Klasse: virtio-blk/net/vsock/console/gpu-optional) + optional QEMU als Paket für exotische Geräte |
| Container | `ctr` (vorhanden: Speicher, CPU-Anteil, Prozesszahl, Netz-View, eigenes Root, max. 8 [belegt-repo]). Ausbau: Limits als dynamische Tabellen, OCI-Image-Import, rootless |
| Orchestrierung | keine eigene. Ein API-Endpunkt kompatibel zu einer Teilmenge der Proxmox-/libvirt-Semantik plus Web-UI. Kubernetes-Knoten erst Phase 3 (CRI-Implementierung) |
| Storage-Pools | ofs2 mit Spiegelung (RAID1/10) Phase 2, Parität (RAID-Z-artig) Phase 3, Snapshots/Replikation per Send/Receive |
| Headless | Profil ohne Compositor/Audio/fUi, Verwaltung per SSH + Web-API |
| Budget | VM-Start (Unikernel- oder Minimal-Gast) ≤ 150 ms, VMM-Overhead ≤ 5 MiB pro VM (Firecracker-Niveau [belegt-web]) |

### N. Embedded, IoT, Echtzeit

- **Zwei Klassen:**
  - **MMU-Klasse (ARM Cortex-A, RISC-V RV64GC, x86 Atom):** Osum-Kern im Profil `embedded`. Ohne Compositor (oder nur Kiosk), ohne Linux-ABI optional, statische Treiberliste, read-only-Image. **Budget: Kern + init ≤ 4 MB Image, ≤ 16 MB RAM im Leerlauf, Boot ≤ 500 ms.**
  - **MCU-Klasse (Cortex-M, RV32):** **Osum-µ**: statischer Kern nach Hubris-Vorbild (Tasks zur Build-Zeit, MPU-Isolation, keine dynamische Allokation, Supervisor-Restart [belegt-web]). Gemeinsam mit Osum sind Firn-Bibliotheken (`lib/std`-Teilmenge, Protokolle), IPC-Nachrichtenformat und Treiber-Schnittstellen für einfache Busse (I2C/SPI/UART). **Budget: ≤ 32 KB Flash, ≤ 8 KB RAM** für den Kern mit 4 Tasks (Zephyr minimal 2–8 KB ROM [belegt-web], wir rechnen 4× wegen Isolation).
- **Echtzeit (Osum):** RT-Klasse, Prioritätsvererbung, IRQ-Threads, `isolcpus`-Äquivalent. **Ziel: Worst-Case-Wakeup-Latenz ≤ 50 µs auf x86 Desktop-Hardware unter Last** (Messung mit cyclictest-Äquivalent, 24 h). PREEMPT_RT-Linux ist der Vergleich [belegt-web: Mainline seit 6.12, Zahlen selbst messen].

### O. Beobachtbarkeit

- **Tracing:** Statische Trace-Punkte (Makro `trace!(id, a, b)`) mit **einem** globalen Ring pro CPU (64 KiB). Aus = 1 vorhergesagter Branch. Export im perfetto-Format. Heute gibt es Dutzende `/proc/*`-Zähler [belegt-repo]. Die werden zu einem Zähler-Register mit Namen und Typ zusammengeführt.
- **Logging:** strukturierte Log-Zeilen (Schlüssel=Wert) in einem Ring + Persistenz pro Boot (begrenzt auf 4 MiB, rotierend). Die zu kurze Log-Rotation hat schon Diagnosen verhindert: HP-Netzlücke 22:05–03:00 fehlte [belegt-repo, Bericht 17.12.].
- **Crash-Reports:** Kern-Panik schreibt einen Minidump (Register, Stack, letzte 256 Trace-Einträge) in einen reservierten Speicherbereich, der den Warmstart überlebt (pstore-Prinzip), und lädt ihn beim nächsten Boot opt-in hoch. `crashd` existiert [belegt-repo].
- **PMU:** Zugriff über Capability, Sampling-Profiler (J).
- **Bloat-Grenze:** Beobachtbarkeit ≤ 1 % CPU im Leerlauf, ≤ 2 MiB RAM.

### P. Qualität

1. **Gates konsolidieren:** 955 Gates [belegt-repo] → Pyramide: (a) Host-Unit-Tests (Sekunden), (b) QEMU-Smoke pro Profil (≤ 10 min), (c) Nightly-Voll (≤ 6 h), (d) Hardware-Farm. Jedes Gate braucht Eigentümer, Laufzeit und Flake-Rate. Gates mit Flake-Rate > 2 % oder ohne Fehlfund in 90 Tagen werden geprüft und zusammengelegt.
2. **Fuzzing:** syzkaller-artiger Syscall-Fuzzer für native ABI + Linux-ABI (Grammatik aus der Syscall-Tabelle), Dateisystem-Image-Fuzzer (ofs2, FAT, ext4-Leser), Netz-Paket-Fuzzer, Compiler-Fuzzer (Firn). Ziel: 24/7 auf 8 Kernen.
3. **Formale Verifikation:** Nur für den **Kern-Unterbau**: IPC-Fastpath, Capability-Tabelle, Seitentabellen-Invarianten. Weg: Modell in TLA+/Lean plus Testorakel, die Implementierung wird gegen das Modell differenziell getestet. Volle Code-Verifikation braucht Verus/Rust (Atmosphere ~2 PJ [belegt-web]). Das ist die eine erlaubte Rust-Zone (B.1), Entscheidung in Phase 2.
4. **Hardware-Farm:** heute HP (Gen9), Dell, Surface (Gen12), dazu ein drittes Gerät fehlt (r10). Ziel Phase 1: 6 Geräte (2× Intel-Laptop, 1× AMD-Laptop, 1× ARM64-Board, 1× RISC-V-Board, 1× Server). Steckdosen-Relais + Serial + Netz-Boot für automatische Läufe.
5. **CI-Budget:** Ein Commit bekommt in ≤ 15 min ein grün/rot. Heute dauern QEMU-Gates in der heavy-Warteschlange Stunden [belegt-repo, Berichte].

### Q. KI-Integration

- **Lokale Modelle:** `runtime-ai` mit llama.cpp (Vulkan) und ONNX Runtime/IREE (SPIR-V) über Mesa. Damit laufen Modelle auf Intel/AMD/NVIDIA (r1860 [belegt-repo]). Vulkan erreicht beim Token-Erzeugen mit coopmat2 annähernd CUDA-Niveau [belegt-web].
- **NPU:** Intel ivpu / AMD XDNA per linuxkpi-Domäne, Ausführung über OpenVINO/ONNX-EP [Annahme: Lizenz und Userspace prüfen].
- **Systemassistent:** `jarvisd` existiert auf dem Gerät [belegt-repo]. Er bekommt Zugriff **nur über den Action-Bus mit eigenen Rechten** (keine Sonderrechte), Bestätigungsdialoge für schreibende Aktionen und lokales Modell zuerst (Cloud opt-in).
- **Firn-Compute:** Firn → SPIR-V-Backend + Mathe-Lib (r1859 [belegt-repo]).

### R. Ökosystem und Strategie

- **Lizenz heute:** Kern-Dateien tragen `GPL-2.0-only` [belegt-repo: SPDX-Header]. Für Apps braucht es eine **Ausnahme analog Linux-Syscall-Note** (Apps über die ABI sind kein abgeleitetes Werk), sonst schreckt das proprietäre Entwickler ab. SDK-Bibliotheken unter MIT/Apache-2.0. **Owner-Entscheidung.**
- **Warum Leute wechseln würden (ehrlich):**
  1. Laptop fühlt sich schneller an: Boot ≤ 5 s, flüssige 120 Hz, wenig RAM. Nur glaubwürdig mit öffentlich reproduzierbaren Messungen gegen Linux/Windows auf derselben Hardware.
  2. Eine Oberfläche, die Windows-Nutzer sofort verstehen (Win11-Look ist Owner-Wunsch [belegt-repo: Gedächtnis]), aber ohne Werbung, Telemetrie-Zwang und Bloat.
  3. Läuft Linux- und Windows-Programme. Ohne das wechselt niemand (Lesson 10).
  4. Server: Proxmox-artig, aber mit atomaren Updates und kleinerem Fußabdruck.
- **Community:** öffentliches Repo, Messdaten öffentlich (Benchmarks als JSONL existieren: `docs/speed-metrics.jsonl` [belegt-repo]), „good first issue“-Pakete, Treiber-Bounties pro PCI-ID.
- **Entwickler-Anreize:** Store ohne Provision bis zu einer Umsatzschwelle [Owner-Entscheidung], SDK mit Hot-Reload, Fremdpakete werden automatisch umgewandelt.

---

## 5. Profile

| Komponente | Embedded (MMU) | Mobile | Desktop/Laptop | Server |
|---|---|---|---|---|
| Kern-Unterbau + IPC + Scheduler | ✔ (RT-Policy) | ✔ (EAS) | ✔ | ✔ (NUMA) |
| Linux-ABI-Personality | optional | ✔ | ✔ | ✔ |
| Treiber-Domänen (linuxkpi) | nein (statische native Liste) | ✔ | ✔ | ✔ (NIC/HBA) |
| Compositor + fUi | Kiosk optional | ✔ (Touch) | ✔ | nein |
| Audio | optional | ✔ | ✔ | nein |
| Mesa/GPU | nein | ✔ | ✔ | optional (Compute) |
| Hypervisor + VMM | nein | nein | optional | ✔ |
| ofs2 | nein (read-only + kleines Daten-FS) | ✔ | ✔ | ✔ + Pools |
| Store/Runtimes | nein | ✔ | ✔ | Container-Images |
| Image-Budget | ≤ 4 MB | ≤ 300 MB (ohne Apps) | **≤ 90 MB Basis** (r12), Runtimes nachladbar | ≤ 60 MB |
| Idle-RAM-Budget | ≤ 16 MB | ≤ 250 MB | **≤ 70 MB Basis-Desktop** (r12), ≤ 400 MB mit Firefox offen | ≤ 48 MB headless |
| Osum-µ (MCU) | eigenes Profil: ≤ 32 KB Flash, ≤ 8 KB RAM | — | — | BMC/Coprozessor |

---

## 6. Performance-Budgets und Messplan

| Metrik | Embedded | Mobile | Desktop | Server | Messmethode | Vergleich / heutiger Wert |
|---|---|---|---|---|---|---|
| Boot (Strom an → nutzbar) | ≤ 0,5 s (Kern→App) | ≤ 8 s | ≤ 5 s (NVMe, ab Firmware-Ende ≤ 1,8 s) | ≤ 3 s bis SSH (ohne Firmware) | Zeitstempel im Kern (TSC/CNTVCT) + Kamera am Gerät für Firmware-Anteil | heute HP Kernel→Taskleiste 10 s, QEMU 2,9 s [belegt-repo] |
| Idle-RAM | ≤ 16 MB | ≤ 250 MB | ≤ 70 MB | ≤ 48 MB | `MemTotal − MemAvailable` nach 5 min Leerlauf, ohne Caches | Windows 11: 2–9 GB je nach Messung, Ubuntu ~1 GB [belegt-web, Qualität niedrig]. Android Go braucht ≥ 2–4 GB Gerät [belegt-web] |
| Image | ≤ 4 MB | ≤ 300 MB | ≤ 90 MB | ≤ 60 MB | Größe System-Slot komprimiert | Ziel r12 [belegt-repo] |
| Syscall (getpid-Äquivalent) | ≤ 60 ns | ≤ 80 ns | ≤ 80 ns | ≤ 80 ns | 10⁷ Schleifen, Median, Bare-Metal | QEMU heute 95 ns, Linux 261 ns [belegt-repo] |
| IPC call/reply RTT | ≤ 1 µs | ≤ 1 µs | ≤ 1 µs | ≤ 1 µs | Ping-Pong 2 Prozesse, gleiche/verschiedene CPU getrennt | seL4 < 900 Zyklen RTT x86 MCS [belegt-web]. Pipe-RTT QEMU 6,6 µs (Linux 38 µs) [belegt-repo] |
| Kontextwechsel | ≤ 0,5 µs | ≤ 0,5 µs | ≤ 0,5 µs | ≤ 0,5 µs | futex-Ping-Pong / 2 | QEMU futex-RTT 4,5 µs [belegt-repo] |
| Datei-Metadaten (create+write 4K+close) | — | ≤ 1,2× Linux | ≤ 1,2× Linux | ≤ 1,0× Linux | `speedcmp` | heute 4,94× [belegt-repo] |
| Frame (120 Hz) | — | Compositor ≤ 2 ms p99 | ≤ 2 ms p99 | — | Trace-Punkte vblank→commit | Surface Worst 15,3 ms [belegt-repo] |
| Input→Photon | — | ≤ 2 Frames | ≤ 2 Frames | — | Highspeed-Kamera (240 fps) + LED-Maus-Klick, 100 Proben | Maus-Lag heute subjektiv sichtbar [belegt-repo, Boss] |
| App-Kaltstart (Rechner/Editor) | — | ≤ 300 ms | ≤ 200 ms | — | Klick → erstes Frame (Trace) | [offen, nicht gemessen] |
| Firefox-Kaltstart | — | ≤ 2 s | ≤ 1,5 s | — | wie oben | [offen] |
| Idle-Akku | — | ≤ 1 %/h Bildschirm aus | s2idle ≤ 1 %/h, Leerlauf Bild an ≤ 3 W | — | Fuel-Gauge 60 min | Surface screen_off 6,7 W [belegt-repo] |
| RT-Wakeup worst | ≤ 20 µs | — | ≤ 50 µs (RT-Klasse) | ≤ 50 µs | cyclictest-Äquivalent 24 h unter Last | PREEMPT_RT-Linux auf gleicher HW messen |

**Messplan-Regeln:**
1. Jeder Wert hat ein Gate mit Ratsche (Muster `tools/speedcmp/gate.sh` [belegt-repo]).
2. Vergleich gegen Linux immer **gepaart** (gleiche Maschine, gleiche Zeit). Windows-Vergleiche nur auf der Hardware-Farm im Dual-Boot.
3. QEMU-Zahlen und Bare-Metal-Zahlen werden nie gemischt. Die heutigen Speedcmp-Werte sind QEMU unter Server-Last 33,6 [belegt-repo] und deshalb nur relativ aussagekräftig.

---

## 7. Red-Team-Analyse: Top 15 Risiken

| # | Risiko | Was bricht zuerst | Gegenmaßnahme | Plan-Anpassung |
|---|---|---|---|---|
| 1 | **Treiberbreite** | Laptop X hat WLAN/Audio ohne Treiber → Nutzer weg | linuxkpi-Build-Farm, Katalog, Hardware-Report opt-in, Prioritätsliste D.3 | Phase 1 Abnahme auf **6 Geräten**, nicht 2 |
| 2 | **GPU-3D fehlt** | Firefox/Video ruckeln auf hohen Auflösungen (heute Software-WebRender) | ADR-D2 B, Compositor mit Cursor-Plane, Firefox-Prefs | GPU-Domäne ist Phase-2-Pflicht, nicht optional |
| 3 | **Bus-Faktor Owner + Firn** | Owner fällt aus → Compiler/Kernel stehen | reproduzierbarer Bootstrap, Doku, gepinnte Releases, Rust-Notausgang für Kern-Unterbau | B.1 Auflage 4 |
| 4 | **Linux-Version-Drift** | Shim hängt hinter Linux, neue HW geht nicht (FreeBSD-Erfahrung [belegt-web]) | max. 2 LTS parallel, automatische Symbol-Diff-Berichte | Shim-Pflege als Dauer-Budget: 1 Personenmonat pro LTS-Sprung [Annahme] |
| 5 | **Fremdcode im Ring 0** (heute linuxkpi-Pakete im Kern) | Exploit über WLAN-Treiber | Treiber-Domänen + IOMMU | A.1, Phase 1 für WLAN |
| 6 | **Metadaten-Langsamkeit** | Entpacken, git, npm, Builds 3–5× langsamer | ofs2-Batching, Dentry-Cache, Messung pro Commit | E.1, Phase 1 Ziel ≤ 2×, Phase 2 ≤ 1,2× |
| 7 | **Kern-GUI/WM im Ring 0** | Absturz in UI-Code = Kernel-Panik | Compositor-Umzug | G.1, Phase 1 |
| 8 | **Kein ASLR** | Exploits trivial wiederverwendbar | ASLR/KASLR | Phase 0 |
| 9 | **Testflut** (955 Gates, Stunden-Wartezeit) | Worker mergen ohne vollen Test, Regressionen landen | Test-Pyramide, Flake-Budget, 15-min-CI | P.1, Phase 0 |
| 10 | **Komplexität durch Profile** | Embedded-Build bricht unbemerkt | Alle 4 Profile in jeder CI, Größen-Ratsche | 3.3 Regel 3 |
| 11 | **App-Ökosystem leer** | Nutzer brauchen Office/Teams/Spiele | Linux-ABI + Wine + Web als Pflicht | K, Phase 1–2 |
| 12 | **IPC-Häufigkeit** (HongMeng-Effekt) | Treiber-Domänen kosten Durchsatz | eng gekoppelte Dienste zusammenlegen, Ringe statt Einzel-Calls | A.1 Revisionskriterium |
| 13 | **Sicherheit der Update-Kette** | Signier-Key kompromittiert = alle Geräte | HSM, Key-Rotation, Rollback-Zähler im TPM | B.3 |
| 14 | **Rechtliches (Codecs, GPL)** | Store-Apps proprietär unsicher, H.264-Encoder | Syscall-Ausnahme, Codecs über HW/Runtime | Owner-Entscheidungen |
| 15 | **„Schnellstes OS“ als Behauptung** | Ein öffentlicher Benchmark widerlegt es → Glaubwürdigkeit weg | Nur gemessene, reproduzierbare Aussagen, gepaarte Vergleiche | 6, Messplan-Regeln |

**Was andere OS-Projekte getötet hat, gegen unseren Plan geprüft:**
- *Treiber* (Haiku, Redox): adressiert durch D. Das Restrisiko bleibt hoch.
- *Apps* (Fuchsia, Windows Phone): K. Linux-ABI und Wine sind die Hebel, Android-Apps bewusst spät.
- *Komplexität/zweites System* (Fuchsia-Neuschreibungen): kein Neuschreiben, **schrittweiser Umbau** des bestehenden Kerns. Der Framekernel ist ein Refactoring-Ziel, kein Neubau.
- *Performance-Versprechen* (Mikrokern-Zeit der 90er): IPC-Budget und Revisionskriterium.

---

## 8. Roadmap

| Phase | Ziel | Abnahme (messbar) | Aufwand [Annahme] | Bewusst weggelassen |
|---|---|---|---|---|
| **0 · Fundament (3 Monate)** | Sicherheits- und Test-Basis | ASLR+KASLR an. Test-Pyramide mit CI ≤ 15 min. `unsafe`-Zählung + Ratsche. Linux-Namenslecks 0 (r1850). Messplan-Gates für 6 Kernwerte | 8 PM | Neue Features |
| **1 · MVP Alltags-Laptop (9 Monate)** | M1–M10 der Roadmap auf 6 Geräten | Boot ≤ 10 s (HP), WLAN 100 MiB stabil, 24 h Dauerlauf, Compositor im Userspace, Cursor-Plane, Datei-Sandbox Standard, WLAN-Treiber in Domäne, Metadaten ≤ 2× Linux, glibc-Runtime + .deb/AppImage-Installation, Firefox stabil 1 h | 40 PM | Android-Apps, RISC-V-Hardware, Server-Pools, eigener 3D-Treiber |
| **2 · Nutzbar (12 Monate)** | GPU, Spiele, Windows-Apps, ARM64-Hardware | Mesa-Vulkan auf Intel+AMD, Firefox mit GPU, Steam/Proton für 10 Testspiele, Wine 64+32-Bit für 20 Test-Apps, ofs2 mit Snapshots als `/data`, Metadaten ≤ 1,2× Linux, ARM64-Laptop oder -Board bootet bis Desktop, Server-Profil mit VMM + Container | 80 PM | Android-Apps, Orchestrierung, IPU6-Kameras |
| **3 · Konkurrenzfähig (18 Monate)** | Universal + Server | RISC-V-Board bis Desktop, Osum-µ auf 2 MCUs, Storage-Pools mit Parität, Kubernetes-Knoten (CRI), Android-Apps (Container), öffentliche Benchmarks gegen Linux/Windows auf 6 Geräten, Verifikation Kern-Unterbau (Modell + differenzielle Tests) | 150 PM | — |

PM = Personenmonate menschlicher Senior-Arbeit. Ein Teil wird mit KI-Workern erledigt. **Wie viel genau, ist nicht belegt.** Die Berichte vom 17.12. zeigen hohen Durchsatz, aber auch Abbrüche, Doppelarbeit auf veralteten Basen und ungetestete Merges [belegt-repo].

---

## 9. Die ersten 30 Tage (sofort startbar)

| Tag | Paket | Ergebnis | Abnahme |
|---|---|---|---|
| 1–2 | `unsafe`-Zähler: Inline-asm, rohe Zeiger und `profile kernel`-Unsafe-Konstrukte pro Datei zählen | `tools/audit/unsafe.py` + Baseline | Zahl steht in Kennzahlen |
| 1–3 | ASLR für Userspace (PIE-Laden + Stack/Heap/mmap-Zufall) | Kernel-Änderung + Gate | 2 Starts → verschiedene Adressen, Gegenprobe |
| 3–5 | KASLR (Kern-Basis zufällig im osboot) | osboot + Relokation | Boot auf HP/Surface/QEMU grün |
| 2–4 | Linux-Namenslecks (r1850) beheben + Gate case-insensitiv | Gate `tiersleak` | 0 Treffer |
| 4–7 | CI-Pyramide Stufe a+b: Host-Unit + 1 QEMU-Smoke pro Profil, Ziel ≤ 15 min | `tools/qa/ci-fast.sh` | Laufzeit gemessen |
| 5–8 | Gate-Inventur: Laufzeit, Flake-Rate, letzter echter Fund für alle 955 Gates | Tabelle im Archiv | Liste „zusammenlegen/löschen“ |
| 6–10 | Profil-Dateien `profiles/{embedded,mobile,desktop,server}.toml` + Build für alle 4 | 4 Images | Größen in Ratsche |
| 8–12 | Idle-RAM-Messung pro Profil (5 min Leerlauf) in QEMU + HP | Gate `idleram` | Wert gegen 70-MB-Ziel |
| 10–14 | Metadaten-Pfad profilieren (create/unlink/mkdir): wo gehen die 4,9× hin? | Flamegraph + Bericht | Top-3-Ursachen benannt |
| 12–16 | Erste Batch-Optimierung im FS (Metadaten-Journal-Batching) | Patch | create+write+close ≤ 3× Linux |
| 10–15 | Hardware-Cursor-Plane als Standard auf Gen12 (Cursor-Stufe am Surface fahren) | Default an | `hw_cursor=1`, Boss-Bestätigung |
| 14–18 | Compositor-Umzug Schritt 1: Display-API (KMS-artig) als Syscall-Satz definieren + Doku | `docs/DISPLAY-API.md` + Header | Review |
| 15–20 | Treiber-Domäne Prototyp: ein einfacher Treiber (virtio-rng oder USB-HID) läuft als Prozess mit `mmio_map`/`irq_bind`/`dma_alloc` | Gate in QEMU | Treiber-Absturz ≠ Kernel-Panik (Gegenprobe) |
| 18–22 | IPC-Benchmark Bare-Metal (HP + Surface): `ipc_call`-RTT, Kontextwechsel, Syscall | `tools/bench/ipc` | Werte gegen Budget 6 |
| 20–25 | ADR-Dateien `docs/adr/ADR-*.md` für alle ADRs dieses Plans anlegen | 8 ADRs (A1–A3, B1, D1, D2, E1, G1) | Gate prüft Format |
| 22–28 | GPU-Domäne Machbarkeit: i915-Symbol-Lücke (1.239) nach Gruppen sortieren, kleinste Gruppe schließen | Bericht + Shim-Patch | Lücke sinkt messbar |
| 25–30 | Hardware-Farm-Gerät 3 und 4 beschaffen und anschließen (AMD-Laptop, ARM64-Board) | Geräte im Lab | Boot-Versuch protokolliert |

---

## 10. Entscheidungen für den Owner

1. **Intel-3D-Route (r1831):** 3D, Compute und Video über Linux-Treiber + Mesa in der Treiber-Domäne, Display/Blit/Compositor bleiben nativ. *Empfehlung: Ja.*
2. **Firn als Kern-Sprache mit Rust-Notausgang** für einen verifizierten Kern-Unterbau (nur falls Firn-Verifikation nicht kommt). *Empfehlung: Ja, Entscheidung in Phase 2.*
3. **Compositor aus dem Kern** (großer Umbau, 34.759 Zeilen). *Empfehlung: Ja, Phase 1.*
4. **Datei-Sandbox Standard für alle Apps**, auch eigene. Das kann kurzfristig Funktionen brechen. *Empfehlung: Ja.*
5. **Lizenz:** GPL-2.0-only für den Kern + Syscall-Ausnahme für Apps + MIT/Apache-2.0 für SDK-Bibliotheken. *Empfehlung: Ja.*
6. **Android-Apps erst Phase 3.** *Empfehlung: Ja.*
7. **Eigenes CoW-FS (ofs2) statt Port eines bestehenden.** Aufwand ≥ 24 PM. *Empfehlung: Ja, aber mit Review nach 6 Monaten. Alternative: bcachefs-Design übernehmen.*
8. **Osum-µ als getrennter MCU-Kern** (kein Ein-Binary-Anspruch). *Empfehlung: Ja.*
9. **Codecs/Patente:** H.264/HEVC-Encoder nur über Hardware oder als Nutzer-Download. *Empfehlung: Ja, rechtlich prüfen lassen.*
10. **Hardware-Budget:** 3 weitere Farm-Geräte (AMD-Laptop, ARM64-Board, RISC-V-Board) + Relais/Serial. *Owner beschafft.*
11. **Öffentlichkeit:** Repo und Benchmarks öffentlich machen (Voraussetzung für Community). *Empfehlung: Ja, nach Phase 0.*
12. **Name/Marke:** OrientOS vs. Osum vs. XOFFI (Namensfrage offen, r13).

---

## 11. Quellen

- seL4 Performance: https://sel4.systems/About/Performance · Devel-Liste (RTT < 900 Zyklen MCS): https://go.mail-archive.com/devel@sel4.systems/msg04195.html
- Asterinas (ATC'25): https://www.usenix.org/conference/atc25/presentation/peng-yuke · https://arxiv.org/abs/2506.03876 · LWN: https://lwn.net/Articles/1022920/
- Unikraft (EuroSys'21): https://arxiv.org/abs/2104.12721 · https://unikraft.org/docs/concepts/performance
- Fuchsia: https://en.wikipedia.org/wiki/Fuchsia_(operating_system) · Pragmatic-Doku: https://fuchsia.googlesource.com/fuchsia/+/19cd81191e02/docs/concepts/principles/pragmatic.md
- HongMeng (OSDI'24): https://www.usenix.org/conference/osdi24/presentation/chen-haibo · Folien: https://usenix.org/system/files/osdi24_slides-chen-haibo.pdf
- LionsOS: https://arxiv.org/abs/2501.06234 · UNSW-Folien: https://cgi.cse.unsw.edu.au/~cs9242/25/lectures/10b-local.pdf
- Android Rust 2025: https://blog.google/security/rust-in-android-move-fast-fix-things/
- io_uring Einschränkungen Google: https://en.wikipedia.org/wiki/Io_uring · https://mail.phoronix.com/news/Google-Restricting-IO_uring · SYSTOR'22-Studie: https://animeshtrivedi.github.io/files/papers/2022-systor-Understanding%20modern%20storage%20APIs:%20a%20systematic%20study%20of%20libaio,%20SPDK,%20and%20io_uring.pdf
- Atmosphere (SOSP'25): https://mars-research.github.io/doc/2025-sosp-atmo.pdf · https://mars-research.github.io/projects/atmo
- Theseus (OSDI'20): https://usenix.org/conference/osdi20/presentation/boos
- Hubris: https://hubris.oxide.computer/ · https://oxide.computer/blog/hubris-and-humility
- FreeBSD drm-kmod: https://freshports.org/graphics/drm-kmod · https://www.freebsd.org/status/report-2025-07-2025-09/drm-drivers-slowdowns_fixes/
- Genode dde_linux: https://genode.org/documentation/release-notes/25.08 · https://www.genode.org/documentation/release-notes/26.05 · https://sel4.systems/Summit/2025/slides/sculpt-os.pdf
- NetBSD Rump: https://en.wikipedia.org/wiki/Rump_kernel · seL4+Rump: https://research.csiro.au/tsblog/using-rump-kernels-to-run-unmodified-netbsd-drivers-on-sel4
- PREEMPT_RT Mainline 6.12: https://phoronix.com/news/Linux-6.12-Does-Real-Time
- Firecracker (NSDI'20): https://css.csail.mit.edu/6.566/2023/readings/firecracker.pdf · https://aws.amazon.com/blogs/opensource/firecracker-open-source-secure-fast-microvm-serverless/
- Zephyr minimal: https://docs.zephyrproject.org/latest/samples/basic/minimal/README.html
- Redox: https://redox-os.org/news · https://en.wikipedia.org/wiki/RedoxOS
- Android Go RAM: https://developer.android.com/guide/topics/androidgo · https://www.gsmarena.com/here_are_googles_new_minimum_ram_and_storage_requirements_for_android_phones-news-67387.php
- ChromeOS Verified Boot: https://www.chromium.org/chromium-os/chromiumos-design-docs/verified-boot · Update-Engine: https://android.googlesource.com/platform/system/update_engine/+/refs/heads/android17-release/README.md
- Rust-GPU-Treiber Linux: https://phoronix.com/news/NVIDIA-Nova-Linux-7.4-Changes · https://phoronix.com/news/Rust-DRM-Drivers-Linux-6.18-Tyr
- Windows/Linux Idle-RAM (niedrige Qualität): https://www.notebookcheck.net/Windows-11-vs-Linux-RAM-usage-in-web-browsing-and-gaming-reveals-big-difference.1359634.0.html
- Binder-Benchmarks (alt): https://source.android.com/docs/core/tests/vts/performance
- Vulkan vs CUDA llama.cpp: https://github.com/ggml-org/llama.cpp/discussions/10879 · https://forums.developer.nvidia.com/t/vulkan-as-alternative-backend-for-llama-cpp/363516
- Repo-Belege: `docs/speed-osum-vs-linux.md`, `docs/LAYERS.md`, `docs/ARCH.md`, `docs/research/OS-DEEP-RESEARCH-2026-12.md`, `docs/research/DRIVERS-SANDBOX-SEARCH-2026-12.md`, `docs/LINUXKPI-PLAN.md`, `docs/DRIVER-TIERS.md`, `docs/APP-RECHTE-ENERGIE.md`, `docs/FOREIGN-APPS.md`, Archiv „Firn vs C Benchmark“, „Firn Compile-Zeit vs gcc/rustc“, Berichte 17.12.2026 in `projects_kb/orientos/reports/`.

---

## 12. Selbstprüfung der Abdeckung

| Punkt | Abgedeckt in | Status |
|---|---|---|
| A Kernel (Typ, Scheduling inkl. RT/Hybrid/NUMA, Speicher, IPC, Syscall-ABI, SMP) | 4.A.1–A.6 | ✔ |
| B Sprache und Sicherheit (Sprache, Memory-Safety, Capabilities, Sandbox, Verified/Secure Boot, TPM, Verschlüsselung, App-Rechte, Supply Chain) | 4.B.1–B.3 | ✔ |
| C Boot/Firmware (UEFI, DT, ACPI, Bootloader, Boot-Ziel, Suspend/Resume) | 4.C | ✔ |
| D Treiber (Modell, Userspace, Isolation, Linux-Kompat-Varianten Shim/DDE/LKL/VM, Prioritäten) | 4.D.1–D.3 | ✔ |
| E Speicher/FS (Design, Snapshots, CoW, Verschlüsselung, Cache, I/O-Pfad) | 4.E | ✔ |
| F Netzwerk (Stack, Zero-Copy, QUIC/TCP, WLAN, VPN, Firewall) | 4.F | ✔ |
| G Grafik/UI (Compositor, GPU-Stack, Protokoll, Fonts, Rendering, 120 Hz, Input-Latenz, a11y, i18n, eine UI) | 4.G | ✔ |
| H Audio, Kamera, Codecs, HW-Decode | 4.H | ✔ |
| I Energie | 4.I | ✔ |
| J App-Modell (ABI, Paket, Sandbox, Updates, Store, SDK, Toolchain, Debugger, Profiler) | 4.J | ✔ |
| K Kompatibilität (POSIX, Linux, Android, Windows, Web/WASM) | 4.K | ✔ |
| L Updates (A/B, Rollback, Delta, immutable) | 4.L | ✔ |
| M Server/Cloud (Hypervisor, Container, Orchestrierung, Headless, Pools) | 4.M | ✔ |
| N Embedded/IoT/RT (Minimalprofil, KB/MB) | 4.N | ✔ |
| O Beobachtbarkeit | 4.O | ✔ |
| P Qualität (Tests, Fuzzing, CI, Farm, Verifikation) | 4.P | ✔ |
| Q KI | 4.Q | ✔ |
| R Ökosystem/Strategie | 4.R | ✔ |
| Ausgabe 1–9 | Kapitel 1, 2, 3, 4, 5, 6, 7, 8, 9 | ✔ |
| Entscheidungen für den Owner | Kapitel 10 | ✔ |

**Bekannte Grenzen dieses Plans:** Mehrere Vergleichszahlen sind aus Sekundärquellen (LionsOS-Netzwerkzahlen, Windows-Idle-RAM, Binder-Latenz von 2017) und als solche markiert. Alle Osum-Tempowerte stammen aus QEMU unter hoher Server-Last. Bare-Metal-Zahlen fehlen und sind das Arbeitspaket von Tag 18–22. Aufwände in PM sind Schätzungen.
