# kernel/acpi

ACPI tables, the AML interpreter and the platform events built on it.

- `aml*.fi`: interpreter (`aml.fi` entry: `eval_node` refuses without an AML error while another CPU is evaluating), module-level `If`/`Else` queue `amlmod.fi` (executed after all tables load), per-method heap retention table `amlkept.fi` (fed by `amlscratch.fi`, printed as `aml_kept:` lines in /proc/acpi), namespace `amlns.fi`, evaluator `amlev.fi` (reuses `NK_NAME` slots in place for scalar stores so polled methods reclaim their scratch heap), objects `amlobj.fi`, fields/regions `amlfield.fi`.
- `amlreg.fi`: `_REG(space, 1)` once per scope that declares an OperationRegion of the GPIO or GenericSerialBus space (the EC has its own call in `ec.fi`; memory/I/O/PCI are not connected on purpose). Firmware flags set there decide the `_STA` of I2C touchpads. `amltrace.fi`: the variables and methods one traced `_STA` evaluation read, shown by `/proc/inputdevs` (`aml_traceN`).
- `acpiev.fi`: lid (`_LID`), battery (`_BIF/_BST`), AC polling and the event counters shown in `/proc/sleep`; `lid_errors` counts only evaluations that failed with an AML error.
- `ec*.fi`, `gpe.fi`, `pm1.fi`, `thermal.fi`: embedded controller, GPE/SCI and thermal zones.

Gates: `tools/s2idle/lid.sh` (lid cycles, real Surface tables, `lid_errors 0`), `tools/acpiev`, AML soak/fuzz gates under `tools/aml*`, `tools/s3acpi`, `tools/acpi` (includes `61-amlsoak.sh`).
