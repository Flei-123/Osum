# kernel/user/codec/h264

H.264 decoder bodies. `kernel/user/codec/h264.fi` keeps the export block and one-line wrappers; sibling modules `h264tab`, `h264b`,
`h264poc`, `h264refs`, `h264direct`, `h264bimix`, `h264bsmot`, `h264dpb` stay next to it.

- `h264base`: shared statics and constants.
- `h264core`: bit reader, parameter sets, accessors, slice header.
- `h264syn`: residual/CAVLC syntax, transforms entry points.
- `h264pred`: intra prediction, inverse transforms, half-pel interpolation.
- `h264nb`: neighbour derivation and luma/chroma motion compensation.
- `h264bpred`: B-slice prediction and direct modes.
- `h264recon` / `h264mb`: reference lists, macroblock reconstruction.
- `h264dec`: macroblock decode and boundary strength.
- `h264lf`: deblocking filter.
- `h264api`: slice decode loop and the public open/decode/drain API.

Gates: `video`, `codec`, `bframes`. Proof of the split: `disdiff.py` over `progdis` of `h264t` (all decoder functions identical).
