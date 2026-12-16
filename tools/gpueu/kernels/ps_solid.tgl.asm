// Tiger Lake pixel shader: one constant colour (red, opaque) to render target 0, SIMD8.
// The four movs fill r124..r127 (red, green, blue, alpha); the send reads them as its payload. Gen12 has no
// scoreboard for plain register dependencies, so the send waits for the closest producer with @1.
mov(8) r124<1>F 0x3f800000F { align1 1Q };
mov(8) r125<1>F 0x00000000F { align1 1Q };
mov(8) r126<1>F 0x00000000F { align1 1Q };
mov(8) r127<1>F 0x3f800000F { align1 1Q };
sendc(8) nullUD r124UD nullUD 0x08031400 0x00000000 render MsgDesc: RT write SIMD8 LastRT Surface = 0 mlen 4 ex_mlen 0 rlen 0 { align1 1Q @1 EOT };
