// SPDX-License-Identifier: GPL-2.0-only
// OS detection the way Insyde firmware does it (ThinkBook 15 G4 \OSTP): CondRefOf (\_OSI), _OSI ("Windows 2015") and CondRefOf (\_OS), run by the PCI root bridge _INI. The touchpad _STA reads all three results, so its trace shows what the interpreter answered (1 = yes, 2 = no).
DefinitionBlock ("", "SSDT", 2, "OSUM", "AMDOSI", 0x00000001)
{
    Name (OSA, 0xA0)
    Name (OSB, 0xB0)
    Name (OSC, 0xC0)
    Method (PRBO, 0, NotSerialized)
    {
        If (CondRefOf (\_OSI, Local0)) { Store (One, OSA) } Else { Store (2, OSA) }
        If (\_OSI ("Windows 2015")) { Store (One, OSB) } Else { Store (2, OSB) }
        If (CondRefOf (\_OS, Local1)) { Store (One, OSC) } Else { Store (2, OSC) }
    }
    Scope (\_SB)
    {
        Device (PCI0)
        {
            Name (_HID, EisaId ("PNP0A08"))
            Name (_UID, One)
            Method (_INI, 0, NotSerialized) { PRBO () }
        }
        Device (I2CA)
        {
            Name (_HID, "AMDI0010")
            Name (_UID, Zero)
            Method (_CRS, 0, NotSerialized)
            {
                Name (RBUF, ResourceTemplate ()
                {
                    Memory32Fixed (ReadWrite, 0xFEDC2000, 0x00001000)
                    Interrupt (ResourceConsumer, Level, ActiveLow, Shared, , , ) { 10 }
                })
                Return (RBUF)
            }
            Name (FMCN, Package () { 0x7B, 0xE5, 0x1E })
        }
        Device (TPD0)
        {
            Name (_HID, "ELAN0678")
            Name (_CID, "PNP0C50")
            Method (_STA, 0, NotSerialized)
            {
                Store (OSA, Local0)
                Store (OSB, Local1)
                Store (OSC, Local2)
                If (LAnd (LEqual (Local0, One), LEqual (Local1, One))) { Return (0x0F) }
                Return (Zero)
            }
            Method (_CRS, 0, NotSerialized)
            {
                Name (SBUF, ResourceTemplate ()
                {
                    I2cSerialBusV2 (0x002C, ControllerInitiated, 0x00061A80, AddressingMode7Bit, "\\_SB.I2CA", 0x00, ResourceConsumer, , Exclusive, )
                })
                Return (SBUF)
            }
        }
    }
}
