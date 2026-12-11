# kernel/acpi

ACPI tables, the AML interpreter and the platform events built on it.

- `aml*.fi`: interpreter (`aml.fi` entry: `eval_node` refuses without an AML error while another CPU is evaluating), namespace `amlns.fi`, objects `amlobj.fi`, fields/regions `amlfield.fi`.
- `acpiev.fi`: lid (`_LID`), battery (`_BIF/_BST`), AC polling and the event counters shown in `/proc/sleep`; `lid_errors` counts only evaluations that failed with an AML error.
- `ec*.fi`, `gpe.fi`, `pm1.fi`, `thermal.fi`: embedded controller, GPE/SCI and thermal zones.

Gates: `tools/s2idle/lid.sh` (lid cycles, real Surface tables, `lid_errors 0`), `tools/acpiev`, AML soak/fuzz gates under `tools/aml*`.
