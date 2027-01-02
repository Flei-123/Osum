# Every SIMD form of kernel/user/fas/fassimd.fi; tools/k16/run.sh compares the octets with GNU as.
.intel_syntax noprefix
.text
.globl _start
_start:
    addps xmm1, xmm2
    addps xmm9, xmm12
    addps xmm3, xmmword ptr [rax + 512]
    mulps xmm1, xmm2
    mulps xmm9, xmm12
    mulps xmm3, xmmword ptr [rax + 512]
    subps xmm1, xmm2
    subps xmm9, xmm12
    subps xmm3, xmmword ptr [rax + 512]
    minps xmm1, xmm2
    minps xmm9, xmm12
    minps xmm3, xmmword ptr [rax + 512]
    maxps xmm1, xmm2
    maxps xmm9, xmm12
    maxps xmm3, xmmword ptr [rax + 512]
    cvttps2dq xmm1, xmm2
    cvttps2dq xmm9, xmm12
    cvttps2dq xmm3, xmmword ptr [rax + 512]
    punpcklbw xmm1, xmm2
    punpcklbw xmm9, xmm12
    punpcklbw xmm3, xmmword ptr [rax + 512]
    punpcklwd xmm1, xmm2
    punpcklwd xmm9, xmm12
    punpcklwd xmm3, xmmword ptr [rax + 512]
    punpckldq xmm1, xmm2
    punpckldq xmm9, xmm12
    punpckldq xmm3, xmmword ptr [rax + 512]
    packuswb xmm1, xmm2
    packuswb xmm9, xmm12
    packuswb xmm3, xmmword ptr [rax + 512]
    punpckhwd xmm1, xmm2
    punpckhwd xmm9, xmm12
    punpckhwd xmm3, xmmword ptr [rax + 512]
    punpckhdq xmm1, xmm2
    punpckhdq xmm9, xmm12
    punpckhdq xmm3, xmmword ptr [rax + 512]
    packssdw xmm1, xmm2
    packssdw xmm9, xmm12
    packssdw xmm3, xmmword ptr [rax + 512]
    punpcklqdq xmm1, xmm2
    punpcklqdq xmm9, xmm12
    punpcklqdq xmm3, xmmword ptr [rax + 512]
    punpckhqdq xmm1, xmm2
    punpckhqdq xmm9, xmm12
    punpckhqdq xmm3, xmmword ptr [rax + 512]
    pcmpgtd xmm1, xmm2
    pcmpgtd xmm9, xmm12
    pcmpgtd xmm3, xmmword ptr [rax + 512]
    pcmpeqb xmm1, xmm2
    pcmpeqb xmm9, xmm12
    pcmpeqb xmm3, xmmword ptr [rax + 512]
    pand xmm1, xmm2
    pand xmm9, xmm12
    pand xmm3, xmmword ptr [rax + 512]
    por xmm1, xmm2
    por xmm9, xmm12
    por xmm3, xmmword ptr [rax + 512]
    pmaddwd xmm1, xmm2
    pmaddwd xmm9, xmm12
    pmaddwd xmm3, xmmword ptr [rax + 512]
    psadbw xmm1, xmm2
    psadbw xmm9, xmm12
    psadbw xmm3, xmmword ptr [rax + 512]
    psubw xmm1, xmm2
    psubw xmm9, xmm12
    psubw xmm3, xmmword ptr [rax + 512]
    psubd xmm1, xmm2
    psubd xmm9, xmm12
    psubd xmm3, xmmword ptr [rax + 512]
    paddw xmm1, xmm2
    paddw xmm9, xmm12
    paddw xmm3, xmmword ptr [rax + 512]
    pmaddubsw xmm1, xmm2
    pmaddubsw xmm9, xmm12
    pmaddubsw xmm3, xmmword ptr [rax + 512]
    psrlw xmm1, xmm2
    psrlw xmm9, xmm12
    psrlw xmm3, xmmword ptr [rax + 512]
    psrld xmm1, xmm2
    psrld xmm9, xmm12
    psrld xmm3, xmmword ptr [rax + 512]
    psrlw xmm1, 3
    psrld xmm10, 16
    psrldq xmm2, 8
    shufps xmm1, xmm2, 78
    shufps xmm8, xmmword ptr [rcx + 512], 1
    movlps xmm1, qword ptr [rax + 512]
    movlps qword ptr [rax + 512], xmm9
    pmovmskb eax, xmm3
    pmovmskb r9d, xmm11
    bsr rax, rcx
    bsr r10d, edx
    cmovz rax, r8
    cmovz ecx, edx
