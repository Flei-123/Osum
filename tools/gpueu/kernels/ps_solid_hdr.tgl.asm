// Tiger Lake pixel shader variant of ps_solid.tgl.asm with a message header: r123 = copy of the thread's r0, then the same
// four colour registers; the send descriptor has header-present set and message length 5. E4d experiment (variant "header").
mov(8) r123<1>UD g0<8,8,1>UD { align1 WE_all 1Q };
mov(8) r124<1>F 0x3f800000F { align1 1Q };
mov(8) r125<1>F 0x00000000F { align1 1Q };
mov(8) r126<1>F 0x00000000F { align1 1Q };
mov(8) r127<1>F 0x3f800000F { align1 1Q };
sendc(8) nullUD r123UD nullUD 0x0a0b1400 0x00000000 render MsgDesc: RT write SIMD8 LastRT Surface = 0 mlen 5 ex_mlen 0 rlen 0 { align1 1Q @1 EOT };
