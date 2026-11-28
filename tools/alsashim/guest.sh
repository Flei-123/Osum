echo "ALSA guest start"
/alsa/client /alsa/libasound.so.2
echo "ALSA rc=$?"
/alsa/client /alsa/libasound_missing.so.2
echo "ALSA neg-missing rc=$?"
echo FX-END
