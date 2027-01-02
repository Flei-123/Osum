# kmsclient

Gate `kmsclient` (`run.sh`): builds `compat/linuxkpi/shim/drmrt/kms_client.c` on the host against `fake_drm.h` and checks in
`client_test.c` that start and hotplug report the CPU writes to i915 after their last atomic commit.
