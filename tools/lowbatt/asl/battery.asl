// A battery the gate drives from outside: one byte in the COM2 scratch register (QEMU monitor `o /b 0x2ff N`).
// bits 0..6 = percent (0 = untouched register, read as 15 %), bit 7 = mains adapter plugged in.
DefinitionBlock ("", "SSDT", 2, "OSUM", "BATLOW", 1)
{
    Scope (\_SB)
    {
        OperationRegion (SCRG, SystemIO, 0x2FF, One)
        Field (SCRG, ByteAcc, NoLock, Preserve) { KNOB, 8 }

        Method (GETK, 0, Serialized)
        {
            Local0 = KNOB
            If (Local0 == Zero) { Return (0x0F) }
            Return (Local0)
        }

        Device (ADP0)
        {
            Name (_HID, "ACPI0003")
            Method (_PSR, 0, NotSerialized) { Return (GETK () >> 7) }
        }

        Device (BAT0)
        {
            Name (_HID, EisaId ("PNP0C0A"))
            Name (_UID, One)
            Name (PKG, Package (0x04) { One, 0x64, 0x0F, 0x2A30 })
            Method (_STA, 0, NotSerialized) { Return (0x1F) }
            Method (_BIF, 0, NotSerialized)
            {
                Return (Package (0x0D) { One, 100, 100, One, 0x2A30, 0x0A, 0x05, One, One, "BAT", "0001", "LION", "osum" })
            }
            Method (_BST, 0, Serialized)
            {
                Local0 = GETK ()
                PKG [Zero] = One
                If (Local0 & 0x80) { PKG [Zero] = 0x02 }
                PKG [0x02] = Local0 & 0x7F
                Return (PKG)
            }
        }
    }
}
