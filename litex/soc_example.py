# Ejemplo de integración en tu SoC de LiteX (ej. fpgbc_soc.py)
from migen.build.generic_platform import Pins, Subsignal, IOStandard
from litex.soc.integration.soc import SoCRegion
from cartridge_litex import CartridgeMemoryController

# 1. Definición de pines del cartucho para la plataforma Gowin (GW2AR-LV18EQ144)
cartridge_io = [
    ("cartridge", 0,
        Subsignal("clk",      Pins("60")),
        Subsignal("wr_n",     Pins("61")),
        Subsignal("rd_n",     Pins("62")),
        Subsignal("cs_n",     Pins("63")),
        Subsignal("cmd_oe",   Pins("48")),
        Subsignal("data_dir", Pins("59")),
        Subsignal("addr",     Pins("64 65 66 67 68 69 70 71 72 76 78 79 80 82 83 84")),
        Subsignal("data",     Pins("45 44 43 42 41 40 39 38")),
        IOStandard("LVCMOS33")
    )
]

# 2. Dentro del método __init__ de tu SoC (BaseSoC):
def add_cartridge_memories(soc, platform):
    platform.add_extension(cartridge_io)
    cart_pads = platform.request("cartridge")

    soc.cartridge = CartridgeMemoryController(platform, cart_pads, flash_wait_cycles=16)

    # Región Flash / ROM (solo lectura, cacheable para ejecución rápida de código)
    soc.bus.add_slave(
        name   = "cart_flash",
        slave  = soc.cartridge.bus_flash,
        region = SoCRegion(origin=0x20000000, size=0x00004000, mode="r", cached=True)
    )

    # Región FRAM (lectura/escritura, 128 KB, sin caché para persistencia inmediata)
    soc.bus.add_slave(
        name   = "cart_fram",
        slave  = soc.cartridge.bus_fram,
        region = SoCRegion(origin=0x30000000, size=0x00020000, mode="rw", cached=False)
    )
