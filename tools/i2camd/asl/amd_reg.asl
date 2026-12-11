// SPDX-License-Identifier: GPL-2.0-only
// Like amd.asl, but the touchpad _STA is 0x0F only after the firmware saw _REG(GenericSerialBus, 1) on I2CA (the Lenovo/Insyde pattern: _REG sets a flag, _STA reads it).
DefinitionBlock ("", "SSDT", 2, "OSUM", "AMDREG", 0x00000001)
{
    Scope (\_SB)
    {
        Device (LID0)
        {
            Name (_HID, EisaId ("PNP0C0D"))
            Method (_LID, 0, NotSerialized) { Return (One) }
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
            Name (RGUP, Zero)
            Name (PWRD, Zero)
            Method (_PS0, 0, NotSerialized) { Store (One, PWRD) }
            OperationRegion (IICR, GenericSerialBus, Zero, 0x0100)
            Method (_REG, 2, NotSerialized)
            {
                If (LEqual (Arg0, 0x09))
                {
                    Store (Arg1, RGUP)
                }
            }
        }
        Device (I2CB)
        {
            Name (_HID, "AMDI0510")
            Name (_UID, One)
            Method (_CRS, 0, NotSerialized)
            {
                Name (RBUF, ResourceTemplate ()
                {
                    Memory32Fixed (ReadWrite, 0xFEDC3000, 0x00001000)
                    Interrupt (ResourceConsumer, Level, ActiveLow, Shared, , , ) { 11 }
                })
                Return (RBUF)
            }
        }
        Device (I2CC)
        {
            Name (_HID, "AMDI0030")
            Name (_UID, 0x02)
            Method (_CRS, 0, NotSerialized)
            {
                Name (RBUF, ResourceTemplate ()
                {
                    Memory32Fixed (ReadWrite, 0xFEDC4000, 0x00001000)
                })
                Return (RBUF)
            }
        }
        Device (TPD0)
        {
            Name (_HID, "ELAN0678")
            Name (_CID, "PNP0C50")
            Method (_STA, 0, NotSerialized)
            {
                If (\_SB.I2CA.RGUP) { Return (0x0F) }
                Return (Zero)
            }
            Name (PWRT, Zero)
            Method (_PS0, 0, NotSerialized) { Store (One, PWRT) }
            Method (_CRS, 0, NotSerialized)
            {
                Name (SBUF, ResourceTemplate ()
                {
                    I2cSerialBusV2 (0x002C, ControllerInitiated, 0x00061A80, AddressingMode7Bit, "\\_SB.I2CA", 0x00, ResourceConsumer, , Exclusive, )
                    GpioInt (Level, ActiveLow, Exclusive, PullUp, 0x0000, "\\_SB.GPIO", 0x00, ResourceConsumer, , ) { 0x0009 }
                })
                Return (SBUF)
            }
            Method (_DSM, 4, Serialized)
            {
                If (LEqual (Arg0, ToUUID ("3CDFF6F7-4267-4555-AD05-B30A3D8938DE")))
                {
                    If (LEqual (Arg2, Zero)) { Return (Buffer (One) { 0x03 }) }
                    If (LEqual (Arg2, One)) { Return (0x0001) }
                }
                Return (Buffer (One) { 0x00 })
            }
        }
        Device (GPIO)
        {
            Name (_HID, "AMDI0030")
            Name (_UID, Zero)
            Method (_CRS, 0, NotSerialized)
            {
                Name (RBUF, ResourceTemplate ()
                {
                    Interrupt (ResourceConsumer, Level, ActiveLow, Shared, , , ) { 7 }
                    Memory32Fixed (ReadWrite, 0xFED81500, 0x00000300)
                })
                Return (RBUF)
            }
        }
    }
}
