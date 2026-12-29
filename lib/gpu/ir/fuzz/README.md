# lib/gpu/ir/fuzz

Random valid programs to compare a back end with the evaluator.

- `maker.fi`: writes a program from a seed. `Limits` say what a back end cannot do or only approximates.
- `state.fi`: inputs, outputs and buffers of a run, and the comparison of two runs.

Users: `tools/gpuir`, `tools/gpueu`.
