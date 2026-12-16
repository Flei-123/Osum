/* SPDX-License-Identifier: GPL-2.0-only */
/* Counter-proof: same processor device, but the method is named XCST, so there is no _CST. */
DefinitionBlock ("nocst.aml", "SSDT", 2, "OSUM", "CSTNONE", 1)
{
    Scope (\_SB)
    {
        Device (C000)
        {
            Name (_HID, "ACPI0007")
            Name (_UID, Zero)
            Method (XCST, 0, NotSerialized)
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
