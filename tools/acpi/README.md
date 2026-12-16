# tools/acpi

QEMU gate for the ACPI stack (tables, SCI, AML namespace, thermal, ECAM).

- Entry: `bash tools/acpi/run.sh [--only name,name] [--list]`; one script per topic in `sections/`
  (`NN-name.sh`), shared helpers in `lib.sh`, firmware samples in `asl/` and `real/`.
- `sections/60-nshold.sh`: the held AML namespace must still list its devices after 250 `/proc/acpi`
  reads (regression: AML frames of `_HID` reads were never returned, the 1 MiB arena heap ran full and
  the ACPI rows of `/proc/drivers` / the device manager disappeared).
- Code under test: `kernel/acpi/` (`aml.fi`, `amlns.fi`, `acpidev.fi`, `acpiev.fi`).
