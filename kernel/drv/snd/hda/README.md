# snd/hda

Intel HD Audio controller driver with its HDMI/DP audio path and codec status.

- Files: hda.fi (controller, codec setup), hdmi.fi + hdmitab.fi (HDMI/DP audio), codecstat.fi (diagnostics), captest.fi (capture self test)
- Gates: hdacap, hdmi, settingssound, traypop, srguest, classes (manifest: tools/qa/gates.tsv)
- Parent layout: kernel/README.md
