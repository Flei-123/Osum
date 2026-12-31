# lib/gpu/i915

Talks to the kernel driver `i915`: opens the GPU, makes memory both sides can use, hands over jobs and waits for them. Knows nothing
about drawing. Used by `lib/gpu/gfx` and `lib/vulkan`.

| file | job |
|---|---|
| `uapi.fi` | ioctl numbers and structs |
| `chip.fi` | PCI ids and unit sizes. Run on real hardware: 5916 (Kaby Lake) and 9A49 (Tiger Lake); the other ids follow the same tables |
| `device.fi` | open device, context, list of all buffers |
| `handle.fi` | buffers of the kernel by number, for `memory.fi` and `lib/gbm` |
| `memory.fi` | buffers, sharing as dma-buf |
| `pool.fi` | small pieces out of large buffers |
| `submit.fi` | run a job, wait, count hangs |
| `signal.fi` | tells that one job is done, also other programs (sync files) |
| `trace.fi` | writes the job of an offline device to a file for `tools/gpuref/decode.sh` |

## Rules

- Addresses are chosen here and never change (softpin). Data has the same address on the CPU and the GPU side; machine code and state
  live in 4 GB zones of their own.
- Only chips that share the last level cache with the CPU: no flushing of CPU caches anywhere.
- After a hang or a refused job the device is `lost` and every later job fails. The caller goes on with the CPU.

Tests: `tools/gpueu/device.fi` on a real device.
