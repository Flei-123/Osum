# WLAN-TREIBER — Plan und Start (Roadmap r21 / r118)

Stand 02.10.2026, Zweig `daily-driver`. Aufbauend auf `docs/WLAN-BEFUND.md`,
`docs/WLAN.md` und `docs/RUNDE-WLAN3.md`. **Jede Aussage ist gekennzeichnet:**
**[Quelle]** (aus Dateien/Docs des Baums gelesen), **[gemessen]** (hier ausgeführt),
**[unbekannt]** (niemand hat es nachgesehen).

## 1. Wo wir stehen

* **[Quelle]** Der ganze Weg oberhalb des Treibers läuft gegen ein simuliertes Gerät
  durch: Suchlauf, Netzwahl, Authentifizierung, Assoziation, 4-Wege-Handschlag, CCMP,
  DHCP, HTTP (`lib/wlan/*.fi`, 4665 Zeilen, `lib/wlan/testdevice.fi`).
* **[Quelle]** Ein Treiber muss **genau vier Funktionen** füllen (`lib/wlan/device.fi`):
  `senden`, `empfangen`, `kanal_setzen`, `schluessel_setzen` — plus die eigene
  Adresse und das Kennzeichen `kann_ccmp`. Firmware, Ringe, Interrupts, Raten,
  Stromsparen sind Privatsache des Treibers.
* **[Quelle]** Ein Ring-3-Programm `wlan` (`kernel/user/wlan.fi`) bedient den Weg;
  `kernel/usb/usb.fi` schreibt für jeden erkannten USB-WLAN-Chip eine Zeile
  `wifi-usb: <Name> (<vid>:<pid>), kein Treiber`; `kernel/lib/chipname.fi` benennt
  Intel-WLAN-Karten am PCI-Bus (AX200/AX201/AX210/7265/8260/8265).
* **[Quelle]** Es gibt **keinen Funktreiber** (r21). QEMU hat kein WLAN-Gerät, der Server
  ist ein Container ohne PCI/USB-Durchreichung (`RUNDE-WLAN3.md` §1, 10 Fragen gemessen).
  Ein Treiber ist deshalb **nur am echten Gerät prüfbar**.

## 2. Das fehlende Wissen — und warum alles daran hängt

Welcher WLAN-Chip in welchem Gerät des Boss steckt, steht **nirgends**:

* **[Quelle]** the Boss's PC ist ein Desktop (Ryzen 7 3800X, Gigabyte B450M S2H, RTX 3060) —
  ohne bekannte WLAN-Karte; der Dell 9020 ist ein OptiPlex-Desktop (nur Ethernet).
* **[Quelle]** `lib/wlan/usbchip.fi` sagt: „In the Boss's Rechner steckt ein USB-WLAN-Stick,
  dessen Chip niemand kennt."
* **[unbekannt]** ob ein Laptop (und welcher) als Alltagsgerät gemeint ist.

**Ohne diese Angabe wäre jeder Treiber ein Ratespiel** — die USB-WLAN-Welt hat mindestens
sechs Familien, die nichts gemeinsam haben.

### Was der Boss tun muss (5 Minuten, am Zielgerät)

Eine der drei Möglichkeiten genügt:

1. **Windows:** `Get-PnpDevice -Class Net | Format-List FriendlyName,InstanceId` (PowerShell)
   — die Zeile mit `PCI\VEN_xxxx&DEV_xxxx` oder `USB\VID_xxxx&PID_xxxx` für das WLAN.
2. **Linux-Stick/anderer Rechner:** `lspci -nn | grep -i -E 'network|wireless'` bzw. `lsusb`.
3. **OrientOS:** Stick starten, im Terminal `wlan` — es zeigt die erkannten Chips; bei
   unbekannten erscheint die Zeile `wifi-usb: ...` bzw. die PCI-Zeile auf der seriellen
   Leitung / im Foto.

## 3. Entscheidungsbaum (Aufwand je Chip-Familie)

Aufwandszahlen **[Quelle]** `RUNDE-WLAN3.md` §7.2, Rest Einschätzung.

| Chip | Weg | Firmware | Aufwand | Bemerkung |
|---|---|---|---|---|
| **Intel AX200** (PCIe, `8086:2723`) | PCIe-Ringe + Kommando-API | proprietäres `.ucode` (1,37 MB) von der Platte | ~6 700 Zeilen (Punkte 1–3, 5, 6) | **braucht Brett mit M.2-Karte**; AX201 = CNVi, deutlich schwerer |
| Intel 7265/8260/8265 | wie AX200, andere Befehle | `.ucode` | ähnlich | Lizenz linux-firmware: Weitergabe erlaubt, nicht ändern |
| **MediaTek MT7601U / MT76x0U/x2U** (USB) | xHCI-Bulk (vorhanden) + Registerzugriff per Vendor-Request | kleine `.bin` (~20–80 KB) | **kleinster Einstieg**, grob 2 000–3 000 Zeilen | offenster der USB-Chips |
| Atheros **AR9271** (`ath9k_htc`, USB) | HTC-Protokoll über Bulk | **freie** Firmware (`htc_9271.fw`) | ~3 000 Zeilen | Firmware unter freier Lizenz — am saubersten |
| Realtek RTL8188/8192/8812 (USB) | Vendor-Requests + H2C | `.bin` | 3 000–4 000 Zeilen | am häufigsten bei billigen Sticks; viele Varianten |
| Broadcom brcmfmac | FullMAC über SDIO/USB/PCIe | `.bin` + NVRAM-Text | hoch | selten am PC |

## 4. Empfehlung

1. **Sofort (ohne Hardware):** nichts am Treiber — Raten wäre Verschwendung (§2).
2. **Wenn der Chip bekannt ist:** den **kleinsten gangbaren Weg** gehen. Hat der Boss
   keinen WLAN-Chip, der sich lohnt: ein **USB-Stick mit MT7612U oder AR9271 (~10 €)**
   als erster Treiber — USB-Bulk läuft über den vorhandenen xHCI-Pfad (kein PCIe-Ring,
   kein IOMMU), die Firmware ist klein bzw. frei, und die vier Funktionen der Tafel
   lassen sich gegen `testdevice.fi`-ähnliche Registerattrappen vorab prüfen.
3. **Danach** den PCIe-Chip des Alltagsgeräts (AX200 o. Ä.), wenn er sich vom Brett
   des Boss bedienen lässt.

## 5. Meilensteine mit Prüfung

| # | Meilenstein | Prüfung | Hardware |
|---|---|---|---|
| M0 | Chip des Geräts bestimmt (§2) | Zeile `wifi-usb:`/PCI-Name im Foto/auf der Leitung | **ja** |
| M1 | Treibergerüst: erkennen, Firmware prüfen (Signatur) und laden, Registerzugriff, `wlan`-Diagnose | Registerattrappe im Test; am Gerät: Chip antwortet (ID-Register) | teils |
| M2 | `empfangen`/`senden`/`kanal_setzen`: Suchlauf zeigt echte Netze | `wlan scan` zeigt SSIDs der Umgebung (Foto) | **ja** |
| M3 | `schluessel_setzen` + Handschlag gegen echten Router | WPA2-Verbindung, DHCP-Adresse, `ping` | **ja** |
| M4 | Stack andocken (`inet.fi` unter echter Karte), `netview`-Kachel, Auto-Verbinden | Alltagstest: Update über WLAN | **ja** |
| M5 | WPA3-SAE, 802.11w | **nicht ohne veröffentlichte Testvektoren** (bleibt abgelehnt, `RUNDE-WLAN3.md` §7.4) | — |

Firmware wird **nie erfunden und nie ungeprüft aus dem Netz geladen**: Quelle ist
`linux-firmware` (Lizenzdatei prüfen), die Datei kommt als signiertes Paket in den Store.

## 6. Hardware-Prüfpunkte für den Boss

* [ ] Welcher WLAN-Chip steckt im Alltagsgerät? (Zeile aus §2)
* [ ] Gibt es ein Gerät mit eigenständiger M.2-WLAN-Karte (AX200, **nicht** AX201)?
* [ ] Serielle Leitung oder zweiter Rechner zum Mitlesen beim Treiberbau.
* [ ] Ersatzweise einen USB-WLAN-Stick mit AR9271 oder MT7612U kaufen (~10 €).

## 7. Was in dieser Runde NICHT gemacht wurde und warum

Kein Treibercode: ohne bekannten Chip wäre er nicht prüfbar und nicht begründbar (§2). Die
Entscheidung steht in der Projektliste („Welcher WLAN-Chip?"). Sobald die Antwort da ist,
beginnt M1 mit dem passenden Zweig der Tabelle in §3.

## 8. Stand 15.10.2026 -- erster Chip-Treiber (M1, AR9271), gegen Simulation

**Laptop HOLO-LAPTOP-3 war offline** (`list_devices`: nur Dell, Desktop) -> Chip bleibt
**[unbekannt]** (M0 offen). Gebaut wurde deshalb der kleinste, freie, ohne Laptop
pruefbare Weg aus §3/§4: **Atheros AR9271 (USB, `ath9k_htc`)**.

* **[Quelle, Linux ath9k, gelesen 15.10.]** Protokoll: Firmware per Vendor-Control-Request
  `0x30` (Chunks <= 4096, `wValue = Adresse >> 8`, ab `0x501000`), dann `0x31`
  (`wValue = 0x903000 >> 8`). Danach HTC auf Interrupt-Pipes 3 (ein) / 4 (aus): READY ->
  Connect-Service (WMI-Control `0x0100`) -> Config-Pipe + Setup-Complete; WMI
  `REG_READ`(20)/`REG_WRITE`(21) sind Big-Endian. Bulk-Pipes 1/2 tragen Rahmen im
  Stream-Format (`len le16 | 0x697e/0x4e00 le16`, auf 4 aufgefuellt).
* **[gemessen]** Firmware `htc_9271-1.4.0.fw` (linux-firmware, 51008 Bytes) hat
  SHA-256 `78f7d592...173eb0`; der Treiber laedt **nur** diese Datei (Pin).
* `lib/wlan/htc.fi` (Codec), `lib/wlan/ar9271.fi` (Treiber ueber eine Transporttafel
  `Xport`: Control/Interrupt-aus/Interrupt-ein), `kernel/user/wlan.fi` neu: `wlan fw`
  (Datei auf Platte suchen, Pin pruefen).
* **[gemessen]** `tools/wlan/run.sh` Abschnitt 12: simulierter Stick (Firn) + unabhaengige
  `struct.pack`-Gegenrechnung (Python); Gegenproben (falsche Adresse, falsche Service-ID)
  schlagen rot an. Siehe Bericht W-WLAN.
* **Nicht gemacht (ehrlich):** M2 (ath9k-Hardware-Init-Tabellen, Tx-/Rx-Deskriptoren,
  Scan, Schluessel) -> `attach_board` gibt bewusst `false`; die vier Funktionen aus
  `device.fi` bleiben ungefuellt. Der Kern bindet den Treiber noch nicht
  (`kernel/usb/usb.fi` gehoert einem anderen Worker): die `wifi-usb:`-Zeile sagt
  weiter "kein Treiber". Ob ein echter AR9271 sich wie die Simulation verhaelt, ist
  **[unbekannt]** bis ein Stick steckt.

### Befehle fuer den Boss (Chip bestimmen, M0)

1. Windows-Laptop, PowerShell: `Get-PnpDevice -Class Net | Format-List FriendlyName,InstanceId`
   -> Zeile mit `PCI\VEN_xxxx&DEV_xxxx` (intern) oder `USB\VID_xxxx&PID_xxxx` (Stick).
2. OrientOS (Stick/Dell mit USB-WLAN): Terminal `wlan chips` (Liste), `wlan fw` (Firmware-
   Datei + Pin); beim Einstecken erscheint `wifi-usb: <Name> (<vid>:<pid>), kein Treiber`.
3. `0cf3:9271` / `0cf3:1006` = AR9271 -> genau dieser Treiber (M1 ruft den Chip an).

## 9. Stand 07.11.2026 -- Intel family 7000 (7260/3160/7265/7265D/3165/3168), gegen Simulation

* **[Quelle]** PCI-Ids aus der Alias-Tabelle des installierten iwlwifi-Moduls (08b1 08b2 08b3 08b4 095a 095b 3165 3166 24fb) und `pcie/drv.c`: 7260 = 08b1/08b2, 3160 = 08b3/08b4, 7265 = 095a/095b (7265D = gleiche Ids, `hw_rev & 0xFFF0 == 0x210`), 3165 = 3165/3166, 3168 = 24fb.
* **[Quelle]** Firmware laut `MODULE_FIRMWARE`: `iwlwifi-7260-17`, `-3160-17`, `-7265-17`, `-7265D-29` (auch 3165/3166), `-3168-29`.
* **[Quelle]** Ladepfad `iwl_pcie_load_given_ucode` (nicht `_8000`): Abschnitte CPU1, bei zwei CPUs (`TLV_NUM_OF_CPU == 2`) `LMPM_SECURE_UCODE_LOAD_CPU2_HDR_ADDR (0x1E7C) = 0x420400` und CPU2-Abschnitte, dann `CSR_INT_MASK = INI_SET_MASK`, `CSR_RESET = 0`. Keine `FH_UCODE_LOAD_STATUS`-Worte, kein WFPM/RELEASE_CPU_RESET.
* **[gemessen]** `tools/wlan/fh7000.sh`: echter Lader `lib/wlan/iwl_fh7000.fi` gegen das Flow-Handler-Modell (`tools/wlan/fh8000.fi`, Modus 32) == Python-Referenz (`fh7000_ref.py`), 12 Gegenproben.
* **[gemessen, Modell]** `apm_init_7000` in `lib/wlan/iwl_pwr.fi` (Dispatch ueber `Probe.fam == FAM_7000` in `apm_init_x`, damit auch `power_up`): DIS_L0S_EXIT_TIMER in CSR_GIO_CHICKEN (nicht das gen2-Bit L1A_NO_L0S_RX), FH-Wartegrenze, HAP_WAKE_L1A, INIT_DONE + Takt, OSC_CLK-Tanz (2x lesen, FORCE_CONTROL setzen, 2x lesen), APMG: CLK_EN = DMA_CLK_RQT, PCIDEV_STT |= L1_ACT_DIS, RTC_INT_STT = RFKILL. Gate `tools/wlan/iwlm2.sh` (Checks S1-S9 in `iwlpwr.fi`, 4 neue Gegenproben): Bitwerte und Reihenfolge aus dem Gedaechtnis von Linux `iwl_pcie_apm_init`, am echten 7260/3160 NICHT bestaetigt; OSC_CLK wird fuer alle 7000er gesetzt (Linux haengt es an `host_interrupt_operation_mode`).
* **Nicht gemacht (ehrlich):** ALIVE-Auswertung der alten Firmware, LMAC-Scan (die 7000er kennen kein UMAC-Scan; `iwl_mvm_scan.fi` ist UMAC-only). Boot nur mit Wort `iwlboot`, nie automatisch. Echte Hardware offen (r118).
