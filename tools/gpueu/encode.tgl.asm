mov(8)          g20<1>F         g18<8,8,1>F     { align1 1Q };
mov(8)          g21<1>D         g19<8,8,1>F     { align1 1Q };
mov(8)          g22<1>F         -g23<8,8,1>D    { align1 1Q };
mov(8)          g24<1>F         0x3fc00000F     { align1 1Q };
mov(8)          g25<1>D         -2D             { align1 1Q };
mov(8)          g26<1>UD        g5.3<0,1,0>UD   { align1 1Q };
mov(1)          g27.2<1>F       0x40000000F     { align1 WE_all 1N };
mov(1)          f1<1>UW         g1.14<0,1,0>UW  { align1 WE_all 1N };
not(8)          g28<1>D         g29<8,8,1>D     { align1 1Q };
rndd(8)         g30<1>F         (abs)g31<8,8,1>F { align1 1Q };
rnde(8)         g32<1>F         g33<8,8,1>F     { align1 1Q };
rndz(8)         g34<1>F         g35<8,8,1>F     { align1 1Q };
mov(8)          g40<1>F         g41<8,4,2>UW    { align1 1Q };
mov(8)          g42<1>UD        g43.1<16,8,2>UW { align1 1Q };
add(8)          g50<1>F         g51<8,8,1>F     -g52<8,8,1>F    { align1 1Q };
add(8)          g53<1>D         g54<8,8,1>D     7D              { align1 1Q };
mul(8)          g55<1>F         g56<8,8,1>F     0xbf000000F     { align1 1Q };
mul(8)          g57<1>D         g58<8,8,1>D     g59<16,8,2>UW   { align1 1Q };
mul(8)          g60<1>D         g61<8,8,1>D     0x0009UW        { align1 1Q };
mul(8)          acc0<1>UD       g61<8,8,1>UD    0xaaabUW        { align1 1Q };
mach(8)         g60<1>UD        g61<8,8,1>UD    0xaaaaaaabUD    { align1 1Q AccWrEnable };
and(8)          g62<1>UD        g63<8,8,1>UD    0x0000001fUD    { align1 1Q };
or(8)           g64<1>UD        g65<8,8,1>UD    g66<8,8,1>UD    { align1 1Q };
xor(8)          g67<1>UD        g68<8,8,1>UD    g69<8,8,1>UD    { align1 1Q };
shr(8)          g70<1>UD        g71<8,8,1>UD    g72<8,8,1>UD    { align1 1Q };
shl(8)          g73<1>D         g74<8,8,1>D     16D             { align1 1Q };
asr(8)          g75<1>D         g76<8,8,1>D     g77<8,8,1>UD    { align1 1Q };
add.sat(8)      g78<1>F         g79<8,8,1>F     g80<8,8,1>F     { align1 1Q };
cmp.l.f0.0(8)   g81<1>D         g82<8,8,1>F     g83<8,8,1>F     { align1 1Q };
cmp.nz.f1.0(8)  null<1>D        g84<8,8,1>D     0D              { align1 1Q };
cmp.le.f0.0(8)  g85<1>UD        g86<8,8,1>UD    g87<8,8,1>UD    { align1 1Q };
(+f0.0) sel(8)  g88<1>F         g89<8,8,1>F     g90<8,8,1>F     { align1 1Q };
sel.ge(8)       g91<1>D         g92<8,8,1>D     g93<8,8,1>D     { align1 1Q };
(-f1) mov(8)  g94<1>F         g95<8,8,1>F     { align1 1Q };
math inv(8)     g10<1>F         g11<8,8,1>F     null<8,8,1>F    { align1 1Q };
math sqrt(8)    g12<1>F         g13<8,8,1>F     null<8,8,1>F    { align1 1Q };
math intdiv(8)  g14<1>UD        g15<8,8,1>UD    g16<8,8,1>UD    { align1 1Q };
mad(8)          g100<1>F        g101<8,8,1>F    g102<8,8,1>F    g103<8,8,1>F { align1 1Q };
mad(8)          g100<1>F        -g104<8,8,1>F   g105<8,8,1>F    (abs)g106<8,8,1>F { align1 1Q };
mad(8)          g100<1>F        g4.3<0,1,0>F    g4.0<0,1,0>F    g2<8,8,1>F { align1 1Q };
mad(8)          g100<1>F        g101<8,8,1>F    -g4.5<0,1,0>F   -g5.7<0,1,0>F { align1 1Q };
send(8)        g120UD          g112UD          nullUD            0x04420304                0x00000000
                            sampler MsgDesc: sample { align1 1Q };
send(8)        g120UD          g112UD          nullUD            0x02106e05                0x00000000
                            hdc1 MsgDesc: read { align1 1Q };
send(8)        nullUD          g112UD          g116UD          0x02026e05                0x00000040
                            hdc1 MsgDesc: write { align1 1Q };
send(8)        nullUD          g112UD          nullUD            0x12080017                0x00000000
                            urb MsgDesc: write { align1 1Q };
send(8)        g120UD          g112UD          g116UD          0x0210b705                0x00000040
                            hdc1 MsgDesc: atomic { align1 1Q };
send(8)        g120UD          g112UD          nullUD            0x0219e000                0x00000000
                            hdc0 MsgDesc: fence { align1 1Q };
send(8)        nullUD          g112UD          nullUD            0x02000004                0x00000000
                            gateway MsgDesc: barrier { align1 1Q };
sendc(8)       nullUD          g112UD          nullUD            0x08031400                0x00000000
                            render MsgDesc: RT write { align1 1Q EOT };
sync bar(1)                     null<0,1,0>UB                   { align1 WE_all 1N };
LABEL0:
(+f0.0) if(8)   JIP: LABEL1       UIP: LABEL2                   { align1 1Q };
break(8)        JIP: LABEL1       UIP: LABEL3                   { align1 1Q };
else(8)         JIP: LABEL2       UIP: LABEL2                   { align1 1Q };
LABEL1:
cont(8)         JIP: LABEL2       UIP: LABEL3                   { align1 1Q };
LABEL2:
endif(8)        JIP: LABEL3                                     { align1 1Q };
halt(8)         JIP: LABEL3       UIP: LABEL4                   { align1 1Q };
LABEL3:
while(8)        JIP: LABEL0                                     { align1 1Q };
LABEL4:
nop                                                             ;
add(8)          g50<1>F         g51<8,8,1>F     g52<8,8,1>F     { align1 1Q @3 };
add(8)          g50<1>F         g51<8,8,1>F     g52<8,8,1>F     { align1 1Q $5.dst };
add(8)          g50<1>F         g51<8,8,1>F     g52<8,8,1>F     { align1 1Q $6.src };
math inv(8)     g10<1>F         g11<8,8,1>F     null<8,8,1>F    { align1 1Q @1 $2 };
sync nop(1)                     null<0,1,0>UB                   { align1 WE_all 1N $7.dst };
