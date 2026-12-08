/* SPDX-License-Identifier: GPL-2.0-only */
/* Lid + Low Power S0 Idle device for the s2idle gate. Every _DSM call writes
 * "<M|I><function digit>" to the QEMU debugcon port (0x402) so the gate can
 * read the exact call sequence from the host. */
DefinitionBlock ("", "SSDT", 2, "OSUM", "LPS0", 1)
{
    Scope (\_SB)
    {
        Device (LID0)
        {
            Name (_HID, EisaId ("PNP0C0D"))
            Method (_LID, 0, NotSerialized) { Return (One) }
        }

        Device (LPS0)
        {
            Name (_HID, "PNP0D80")
            Name (_UID, Zero)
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
