# lib/disks

Headless disk library (design: docs/DISKS.md): read tables (`table`), edit GPT/MBR (`gptw`, `mbrw`), format
(`ofsfmt`), grow the last partition (`tailgrow`), move the system into a bigger gap (`rootgrow`), policy (`guard`).
Gates: `tools/disks`, `tools/diskresize`, `tools/rootmove`.
