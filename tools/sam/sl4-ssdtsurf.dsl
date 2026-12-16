DefinitionBlock ("", "SSDT", 2, "MSFT  ", "SsdtSurf", 0x00001000)
{
    External (\_SB.PC00.UA00, DeviceObj)
    External (\_SB.GPI0, DeviceObj)

    Scope (\_SB)
    {
        Device (SSH)
        {
            Name (_HID, "MSHW0084")
            Name (_S0W, 0x03)
            Name (PSBR, 0x003D0900)
            Method (_STA, 0, NotSerialized)
            {
                Return (0x0F)
            }
            Name (SBUF, ResourceTemplate ()
            {
                UartSerialBusV2 (0x00000000, DataBitsEight, StopBitsOne,
                    0xC0, LittleEndian, ParityTypeNone, FlowControlHardware,
                    0x0040, 0x0040, "\\_SB.PC00.UA00",
                    0x00, ResourceConsumer, _Y3B, Exclusive,
                    )
                GpioInt (Edge, ActiveHigh, SharedAndWake, PullNone, 0x0000,
                    "\\_SB.GPI0", 0x00, ResourceConsumer, ,
                    )
                    {
                        0x012A
                    }
            })
            CreateDWordField (SBUF, \_SB.SSH._Y3B._SPE, BAUD)
            Method (_INI, 0, NotSerialized)
            {
                BAUD = PSBR
            }
            Method (_CRS, 0, NotSerialized)
            {
                Return (SBUF)
            }
        }
    }
}
