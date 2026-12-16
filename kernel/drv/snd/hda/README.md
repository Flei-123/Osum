# snd/hda

Intel HD Audio controller driver with its HDMI/DP audio path and codec status.

- Files: hda.fi (controller, codec setup), hdmi.fi + hdmitab.fi (HDMI/DP audio), codecstat.fi (diagnostics), captest.fi (capture self test)
- Gates: hdacap, hdmi, settingssound, traypop, srguest, classes (manifest: tools/qa/gates.tsv)
- Parent layout: kernel/README.md
- Codec quirks: `apply_quirks` in hda.fi runs the plan from `lib/hdaquirk` (table keyed by codec id + codec subsystem id) before the output path on every init/resume; `/proc/audio` shows `subsys`, `quirks`, `quirkops`. Gate: `tools/hdaquirk`.

## Surface Laptop 4 (Realtek ALC274, subsystem 10ec:123e)

Evidence: `/proc/audio` of the unit (controller 8086:a0c8, codec `cad=0` ALC274 rev 0x00100004, `cad=2` Intel HDMI).

- Pins: 0x1b speaker (`cfg=0x90170110`, fixed, EAPD), 0x21 headphone jack (`cfg=0x03211020`, presence detect, EAPD), 0x19 headset mic on the same jack (`cfg=0x03a11040`), 0x12 internal mic (`cfg=0xb7a60130`, connection type "other digital" = DMIC).
- Linux reference (`sound/hda/codecs/realtek/alc269.c`): there is NO `SND_PCI_QUIRK` for 10ec:123e; the unit runs the generic ALC274 setup (UAJ Vref by verb, `alc294_hp_init` depop). The quirk table keeps that generic row and adds a 10ec:123e row that only restarts the headphone jack detector (COEF 0x4a bit 15), which Linux does for the sibling Intel reference ids via `ALC295_FIXUP_CHROME_BOOK`. This borrowed step is NOT verified on the unit.
- Output: `pinpick.out_score` ranks the speaker 0x1b (379) above the jack 0x21 (358), so the stream goes to the speaker; `hda_path.setup_hp_jack` routes the jack pin to the same converter and `hda_jack` polls verb 0xF09 on 0x21: plug in = speaker pin control off AND speaker EAPD off, plug out = both back on.
- Capture: a plugged headset mic (0x19, 80 % Vref set by `cap_wire`) beats the internal mic, which beats an empty jack. The path is chosen when the capture opens (no live switch while recording).
- HONEST LIMIT: the internal microphone array of this machine is probably wired to the PCH DMIC pins and served by the Intel DSP (NHLT/SOF), not by the codec: the HDA controller 8086:a0c8 is the Tiger Lake smart-sound block, and pin 0x12 may capture silence. This driver has no DSP/NHLT support and the DMIC wiring was not measured here, so the headset mic on 0x19 is the only mic path that is expected to work. Pin 0x12 and 0x19 `pincap` values were not captured; the host oracle assumes only the input (0x20) and presence (0x04) bits.
- Still unmeasured on the unit: speaker loudness/click on plug transitions, `quirks=0x5` (rows 0 + 2) in `/proc/audio`, 0x19 behaviour with a real headset.
- Tests: `tools/hdaquirk` (Surface plan, ranking, auto-mute with mutation controls), `tools/audioproc`, `tools/hda/cap.sh`.
