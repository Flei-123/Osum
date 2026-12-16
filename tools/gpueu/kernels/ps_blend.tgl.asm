// Tiger Lake pixel shader for the blended rectangle: a constant colour with alpha 0.5 (not premultiplied). The blend
// itself is fixed function (BLEND_STATE, source alpha over inverse source alpha); the kernel only supplies the source.
mov(8) r124<1>F 0x00000000F { align1 1Q };
mov(8) r125<1>F 0x3f000000F { align1 1Q };
mov(8) r126<1>F 0x3f800000F { align1 1Q };
mov(8) r127<1>F 0x3f000000F { align1 1Q };
sendc(8) nullUD r124UD nullUD 0x08031400 0x00000000 render MsgDesc: RT write SIMD8 LastRT Surface = 0 mlen 4 ex_mlen 0 rlen 0 { align1 1Q @1 EOT };
