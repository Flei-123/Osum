/* SPDX-License-Identifier: GPL-2.0-only */
/* Surface-style LPS0 device: the vendor id in _HID, PNP0D80 only in _CID
 * (as the Surface Laptop 4 PEPD). Same _DSM as lps0.asl: every call writes
 * "<M|I><function digit>" to the QEMU debugcon port (0x402). No lid here, so
 * it combines with tools/acpiev/asl/laptop.asl. */
DefinitionBlock ("", "SSDT", 2, "OSUM", "PEPD", 1)
{
    Scope (\_SB)
    {
        Device (PEPD)
        {
            Name (_HID, "INT33A1")
            Name (_CID, EisaId ("PNP0D80"))
            Name (_UID, One)
            OperationRegion (DBGP, SystemIO, 0x0402, One)
            Field (DBGP, ByteAcc, NoLock, Preserve) { DBGB, 8 }

            Method (_DSM, 4, Serialized)
            {
                If (LEqual (Arg0, ToUUID ("11e00d56-ce64-47ce-837b-1f898f9aa461")))
                {
                    Store (0x4D, DBGB)
                    Store (Add (0x30, Arg2), DBGB)
                    If (LEqual (Arg2, Zero)) { Return (Buffer (0x02) { 0x99, 0x01 }) }
                    Return (Zero)
                }
                If (LEqual (Arg0, ToUUID ("c4eb40a0-6cd2-11e2-bcfd-0800200c9a66")))
                {
                    Store (0x49, DBGB)
                    Store (Add (0x30, Arg2), DBGB)
                    If (LEqual (Arg2, Zero)) { Return (Buffer (One) { 0x79 }) }
                    Return (Zero)
                }
                Return (Buffer (One) { 0x00 })
            }
        }
    }
}
