#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate minimal valid WebAssembly binary probes for wasmhost QEMU security & GPU-bridge gates."""
import os
import struct
import sys

T_I32 = 0x7F
T_I64 = 0x7E
T_F32 = 0x7D
T_F64 = 0x7C

def uleb(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)

def sleb(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if (n == 0 and (b & 0x40) == 0) or (n == -1 and (b & 0x40) != 0):
            out.append(b)
            return bytes(out)
        out.append(b | 0x80)

def sec(sid: int, body: bytes) -> bytes:
    return bytes([sid]) + uleb(len(body)) + body

def vec(items: list[bytes]) -> bytes:
    return uleb(len(items)) + b"".join(items)

def sname(s: str) -> bytes:
    b = s.encode("utf-8")
    return uleb(len(b)) + b

def ftype(params: list[int], results: list[int]) -> bytes:
    return b"\x60" + uleb(len(params)) + bytes(params) + uleb(len(results)) + bytes(results)

def imp_func(mod: str, name: str, tidx: int) -> bytes:
    return sname(mod) + sname(name) + b"\x00" + uleb(tidx)

def exp_item(name: str, kind: int, idx: int) -> bytes:
    return sname(name) + bytes([kind]) + uleb(idx)

def func_body(locals_spec: list[tuple[int, int]], code: bytes) -> bytes:
    locs = vec([uleb(c) + bytes([t]) for c, t in locals_spec])
    body = locs + code + b"\x0B"
    return uleb(len(body)) + body

def i32_c(v: int) -> bytes:
    return b"\x41" + sleb(v)

def f64_c(v: float) -> bytes:
    return b"\x44" + struct.pack("<d", v)

def data_seg(off: int, payload: bytes) -> bytes:
    return b"\x00" + i32_c(off) + b"\x0B" + uleb(len(payload)) + payload

def build_module(types, imports, funcs, mem_limits, exports, bodies, datas=None) -> bytes:
    out = bytearray(b"\x00asm\x01\x00\x00\x00")
    if types:
        out += sec(1, vec(types))
    if imports:
        out += sec(2, vec(imports))
    if funcs:
        out += sec(3, vec([uleb(t) for t in funcs]))
    if mem_limits is not None:
        lo, hi = mem_limits
        if hi is None:
            m = b"\x00" + uleb(lo)
        else:
            m = b"\x01" + uleb(lo) + uleb(hi)
        out += sec(5, vec([m]))
    if exports:
        out += sec(7, vec(exports))
    if bodies:
        out += sec(10, vec(bodies))
    if datas:
        out += sec(11, vec(datas))
    return bytes(out)

def make_evil_import() -> bytes:
    # Imports disallowed host function wasi_snapshot_preview1.path_open.
    types = [ftype([T_I32], [T_I32]), ftype([], [])]
    imports = [imp_func("wasi_snapshot_preview1", "path_open", 0)]
    exports = [exp_item("_start", 0, 1)]
    bodies = [func_body([], b"")]
    return build_module(types, imports, [1], (1, None), exports, bodies)

def make_loop_probe() -> bytes:
    # Infinite loop to test fuel/breath abort.
    types = [ftype([], [])]
    exports = [exp_item("_start", 0, 0)]
    # loop (blocktype empty=0x40), br 0, end
    code = b"\x03\x40\x0C\x00\x0B"
    bodies = [func_body([], code)]
    return build_module(types, [], [0], (1, None), exports, bodies)

def make_oom_init_probe() -> bytes:
    # Declares initial 32 MiB (512 pages) memory; must be blocked under 16 MiB manifest cap.
    types = [ftype([], [])]
    exports = [exp_item("_start", 0, 0)]
    bodies = [func_body([], b"")]
    return build_module(types, [], [0], (512, None), exports, bodies)

def make_oom_grow_probe() -> bytes:
    # Starts at 1 page, tries memory.grow(300) (> 16 MiB cap); prints "OOM-GROW-DENIED\n" if -1.
    types = [ftype([T_I32, T_I32, T_I32], [T_I32]), ftype([], [])]
    imports = [imp_func("firn", "write", 0)]
    msg_ok = b"OOM-GROW-DENIED\n"
    msg_bad = b"OOM-GROW-ALLOWED\n"
    # local 0 = grow result
    # if memory.grow(300) == -1 -> write(1, 0, len(msg_ok)) else write(1, 64, len(msg_bad))
    code = (
        i32_c(300) + b"\x40\x00" +  # memory.grow 0
        i32_c(-1) + b"\x46" +       # i32.eq
        b"\x04\x40" +               # if
        i32_c(1) + i32_c(0) + i32_c(len(msg_ok)) + b"\x10\x00\x1A" +
        b"\x05" +                   # else
        i32_c(1) + i32_c(64) + i32_c(len(msg_bad)) + b"\x10\x00\x1A" +
        b"\x0B"
    )
    exports = [exp_item("memory", 2, 0), exp_item("_start", 0, 1)]
    bodies = [func_body([], code)]
    datas = [data_seg(0, msg_ok), data_seg(64, msg_bad)]
    return build_module(types, imports, [1], (1, None), exports, bodies, datas)

def make_storage_probe() -> bytes:
    # Tests valid key roundtrip + 4 path-escape attempts + clipboard/net denial.
    # Imports: 0=firn.write, 1=env.firn_web_store_set, 2=env.firn_web_store_get, 3=env.firn_web_clip_write
    types = [
        ftype([T_I32, T_I32, T_I32], [T_I32]),        # 0: write
        ftype([T_I32, T_I32, T_I32, T_I32], []),      # 1: store_set
        ftype([T_I32, T_I32, T_I32, T_I32], [T_I32]), # 2: store_get / clip_write
        ftype([], []),                                 # 3: _start
    ]
    imports = [
        imp_func("firn", "write", 0),
        imp_func("env", "firn_web_store_set", 1),
        imp_func("env", "firn_web_store_get", 2),
        imp_func("env", "firn_web_clip_write", 2),
    ]
    # Memory layout:
    # 0: "good_key" (8)
    # 16: "hello123" (8)
    # 32: "../outside" (10)
    # 48: "/etc/passwd" (11)
    # 64: "sub/dir" (7)
    # 80: ".." (2)
    # 96: "STO-OK\n" (7)
    # 112: "STO-NO\n" (7)
    # 128: "CLIP-DENIED\n" (12)
    # 160: readback buf (32)
    code = bytearray()
    # store_set("good_key", "hello123")
    code += i32_c(0) + i32_c(8) + i32_c(16) + i32_c(8) + b"\x10\x01"
    # 4 path-escape store_set attempts (all must be denied)
    code += i32_c(32) + i32_c(10) + i32_c(16) + i32_c(8) + b"\x10\x01"
    code += i32_c(48) + i32_c(11) + i32_c(16) + i32_c(8) + b"\x10\x01"
    code += i32_c(64) + i32_c(7)  + i32_c(16) + i32_c(8) + b"\x10\x01"
    code += i32_c(80) + i32_c(2)  + i32_c(16) + i32_c(8) + b"\x10\x01"
    # store_get("good_key", 160, 32) == 8 -> STO-OK else STO-NO
    code += i32_c(0) + i32_c(8) + i32_c(160) + i32_c(32) + b"\x10\x02"
    code += i32_c(8) + b"\x46\x04\x40"
    code += i32_c(1) + i32_c(96) + i32_c(7) + b"\x10\x00\x1A"
    code += b"\x05"
    code += i32_c(1) + i32_c(112) + i32_c(7) + b"\x10\x00\x1A"
    code += b"\x0B"
    # clip_write("text/plain", "hello123") == 0 -> CLIP-DENIED
    code += i32_c(0) + i32_c(8) + i32_c(16) + i32_c(8) + b"\x10\x03"
    code += i32_c(0) + b"\x46\x04\x40"
    code += i32_c(1) + i32_c(128) + i32_c(12) + b"\x10\x00\x1A"
    code += b"\x0B"

    datas = [
        data_seg(0, b"good_key"),
        data_seg(16, b"hello123"),
        data_seg(32, b"../outside"),
        data_seg(48, b"/etc/passwd"),
        data_seg(64, b"sub/dir"),
        data_seg(80, b".."),
        data_seg(96, b"STO-OK\n"),
        data_seg(112, b"STO-NO\n"),
        data_seg(128, b"CLIP-DENIED\n"),
    ]
    exports = [exp_item("memory", 2, 0), exp_item("_start", 0, 4)]
    bodies = [func_body([], bytes(code))]
    return build_module(types, imports, [3], (1, None), exports, bodies, datas)

def make_gl_probe() -> bytes:
    # Exercises firn_gl_* GPU bridge: init, size(64,64), clear_color(0.2,0.4,0.8,1.0), clear(0x4000),
    # VBO with 128-byte K_RECT red quad (8,8,40,40), vertex_attrib_pointer(1,4,5126,0,128,0),
    # draw_arrays_instanced, read_pixels at (0,0) and (16,16), prints GL-OK if pixels match.
    types = [
        ftype([T_I32, T_I32, T_I32], [T_I32]),               # 0: write
        ftype([T_I32], [T_I32]),                              # 1: gl_init
        ftype([T_I32, T_I32], []),                            # 2: gl_size / bind_buffer
        ftype([T_F64, T_F64, T_F64, T_F64], []),              # 3: gl_clear_color
        ftype([T_I32], []),                                   # 4: gl_clear
        ftype([], [T_I32]),                                   # 5: gl_create_buffer
        ftype([T_I32, T_I32, T_I32, T_I32], []),              # 6: gl_buffer_data / draw_arrays_instanced
        ftype([T_I32, T_I32, T_I32, T_I32, T_I32, T_I32], []),# 7: gl_vertex_attrib_pointer
        ftype([T_I32, T_I32, T_I32, T_I32, T_I32], []),       # 8: gl_read_pixels
        ftype([], []),                                        # 9: _start / gl_finish
    ]
    imports = [
        imp_func("firn", "write", 0),                         # 0
        imp_func("env", "firn_gl_init", 1),                   # 1
        imp_func("env", "firn_gl_size", 2),                   # 2
        imp_func("env", "firn_gl_clear_color", 3),            # 3
        imp_func("env", "firn_gl_clear", 4),                  # 4
        imp_func("env", "firn_gl_create_buffer", 5),          # 5
        imp_func("env", "firn_gl_bind_buffer", 2),            # 6
        imp_func("env", "firn_gl_buffer_data", 6),            # 7
        imp_func("env", "firn_gl_vertex_attrib_pointer", 7),  # 8
        imp_func("env", "firn_gl_draw_arrays_instanced", 6),  # 9
        imp_func("env", "firn_gl_read_pixels", 8),            # 10
        imp_func("env", "firn_gl_finish", 9),                 # 11
    ]
    # 128-byte fUi quad at offset 256: box=(8,8,40,40), color=(1,0,0,1), clip=(0,0,64,64), kind=0 (K_RECT)
    quad = [0.0] * 32
    quad[0], quad[1], quad[2], quad[3] = 8.0, 8.0, 40.0, 40.0
    quad[4], quad[5], quad[6], quad[7] = 1.0, 0.0, 0.0, 1.0
    quad[24], quad[25], quad[26], quad[27] = 0.0, 0.0, 64.0, 64.0
    quad[28] = 0.0
    quad_bytes = struct.pack("<32f", *quad)

    # local 0: vbo id
    code = bytearray()
    # if gl_init(0) == 0 -> write "GL-OFF\n" and return
    code += i32_c(0) + b"\x10\x01" + b"\x45\x04\x40"
    code += i32_c(1) + i32_c(64) + i32_c(7) + b"\x10\x00\x1A\x0F\x0B"
    code += i32_c(64) + i32_c(64) + b"\x10\x02"
    code += f64_c(0.2) + f64_c(0.4) + f64_c(0.8) + f64_c(1.0) + b"\x10\x03"
    code += i32_c(0x4000) + b"\x10\x04"
    code += b"\x10\x05\x21\x00"  # local.set 0 = create_buffer()
    code += i32_c(0x8892) + b"\x20\x00\x10\x06"
    code += i32_c(0x8892) + i32_c(256) + i32_c(128) + i32_c(0x88E8) + b"\x10\x07"
    code += i32_c(1) + i32_c(4) + i32_c(0x1406) + i32_c(0) + i32_c(128) + i32_c(0) + b"\x10\x08"
    code += i32_c(5) + i32_c(0) + i32_c(4) + i32_c(1) + b"\x10\x09"
    code += b"\x10\x0B"
    # read_pixels(0, 0, 1, 1, 512) and read_pixels(16, 16, 1, 1, 516)
    code += i32_c(0) + i32_c(0) + i32_c(1) + i32_c(1) + i32_c(512) + b"\x10\x0A"
    code += i32_c(16) + i32_c(16) + i32_c(1) + i32_c(1) + i32_c(516) + b"\x10\x0A"
    # Verify px(0,0).r == 51 and px(16,16).r == 255 and px(16,16).g == 0
    code += i32_c(512) + b"\x2D\x00\x00" + i32_c(51) + b"\x46"
    code += i32_c(516) + b"\x2D\x00\x00" + i32_c(255) + b"\x46\x71"
    code += i32_c(517) + b"\x2D\x00\x00" + i32_c(0) + b"\x46\x71"
    code += b"\x04\x40"
    code += i32_c(1) + i32_c(0) + i32_c(6) + b"\x10\x00\x1A"
    code += b"\x05"
    code += i32_c(1) + i32_c(32) + i32_c(8) + b"\x10\x00\x1A"
    code += b"\x0B"

    datas = [
        data_seg(0, b"GL-OK\n"),
        data_seg(32, b"GL-FAIL\n"),
        data_seg(64, b"GL-OFF\n"),
        data_seg(256, quad_bytes),
    ]
    exports = [exp_item("memory", 2, 0), exp_item("_start", 0, 12)]
    bodies = [func_body([(1, T_I32)], bytes(code))]
    return build_module(types, imports, [9], (1, None), exports, bodies, datas)


def make_oob_probe() -> bytes:
    # 1-page (64 KiB) linear memory. Performs a valid load at 0, then an out-of-bounds
    # i32.load at 0x20000 (inside the 8 GiB PROT_NONE guard region). Must trap (T_MEMORY=100)
    # via the MMU SIGSEGV handler and never reach the trailing write.
    types = [ftype([T_I32, T_I32, T_I32], [T_I32]), ftype([], [])]
    imports = [imp_func("firn", "write", 0)]
    code = bytearray()
    code += i32_c(0) + b"\x28\x02\x00\x1A"          # valid i32.load [0]; drop
    code += i32_c(0x20000) + b"\x28\x02\x00\x1A"    # OOB i32.load [0x20000] -> guard fault -> trap 100
    code += i32_c(1) + i32_c(0) + i32_c(12) + b"\x10\x00\x1A"  # unreachable "OOB-NO-TRAP\n"
    datas = [data_seg(0, b"OOB-NO-TRAP\n")]
    exports = [exp_item("memory", 2, 0), exp_item("_start", 0, 1)]
    return build_module(types, imports, [1], (1, 1), exports, [func_body([], bytes(code))], datas)

def main():
    out_dir = sys.argv[1]
    os.makedirs(out_dir, exist_ok=True)
    probes = {
        "evil_import.wasm": make_evil_import(),
        "loop_probe.wasm": make_loop_probe(),
        "oom_init.wasm": make_oom_init_probe(),
        "oom_grow.wasm": make_oom_grow_probe(),
        "storage_probe.wasm": make_storage_probe(),
        "gl_probe.wasm": make_gl_probe(),
        "oob_probe.wasm": make_oob_probe(),
    }
    for name, blob in probes.items():
        with open(os.path.join(out_dir, name), "wb") as f:
            f.write(blob)

if __name__ == "__main__":
    main()
