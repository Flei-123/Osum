// ACPI battery for tools/qsbattery: every _BST read finds 5 % less (the kernel reads every 10 s).
DefinitionBlock ("", "SSDT", 2, "OSUM", "BATDRAIN", 1)
{
    Scope (\_SB)
    {
        Device (BAT0)
        {
            Name (_HID, EisaId ("PNP0C0A"))
            Name (_UID, One)
            Name (LEFT, 0x0BB8)
            Name (STAT, Package (0x04) { One, 0x01F4, 0x0BB8, 0x2EE0 })
            Method (_STA, 0, NotSerialized) { Return (0x1F) }
            Method (_BIF, 0, NotSerialized)
            {
                Return (Package (0x0D) { One, 0x0BB8, 0x0BB8, One, 0x2A30, 0x01F4, 0x00C8, 0x0A, 0x0A, "BAT", "0001", "LION", "osum" })
            }
            Method (_BST, 0, Serialized)
            {
                If (LGreater (LEFT, 0x012C))
                {
                    Subtract (LEFT, 0x96, LEFT)
                }
                Store (LEFT, Index (STAT, 0x02))
                Return (STAT)
            }
        }
    }
}
