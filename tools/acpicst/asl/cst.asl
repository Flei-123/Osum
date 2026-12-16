/* SPDX-License-Identifier: GPL-2.0-only */
/* Zen-style _CST: C1 FFH (MWAIT hint 0), C2 and C3 as SystemIO port reads (like AMD Barcelo firmware). */
DefinitionBlock ("cst.aml", "SSDT", 2, "OSUM", "CSTTEST", 1)
{
    Scope (\_SB)
    {
        Device (C000)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, Zero)
            Method (_CST, 0, NotSerialized)
            {
                Return (Package (0x04)
                {
                    0x03,
                    Package (0x04)
                    {
                        ResourceTemplate () { Register (FFixedHW, 0x02, 0x02, 0x0000000000000000, 0x01, ) },
                        One, One, Zero
                    },
                    Package (0x04)
                    {
                        ResourceTemplate () { Register (SystemIO, 0x08, 0x00, 0x0000000000000414, , ) },
                        0x02, 0x12, Zero
                    },
                    Package (0x04)
                    {
                        ResourceTemplate () { Register (SystemIO, 0x08, 0x00, 0x0000000000000415, , ) },
                        0x03, 0x015E, Zero
                    }
                })
            }
        }
    }
}
