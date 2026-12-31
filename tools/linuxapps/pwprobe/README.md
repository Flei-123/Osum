# tools/linuxapps/pwprobe

Manual probe: does Alpine's PipeWire daemon carry a video stream on the Osum kernel? Basis for screen sharing
(roadmap r148).

    bash tools/linuxapps/pwprobe/prep.sh <workdir>
    MEM=1024 TMO=420 /root/jarvis/bin/heavy bash tools/linuxapps/run.sh <workdir> tools/linuxapps/pwprobe/guest.sh <outdir>

Result in `<outdir>/ser.clean` (`PW ...` lines). Related gate: `ONLY=t_procroot tools/unterbau/run.sh`.
