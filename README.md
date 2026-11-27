# FPGBC Cartucho — Integración Wishbone en LiteX

Repositorio con la adaptación completa de los controladores de memoria **FRAM (`FM28V100`, 128 KB)** y **Flash/ROM (`S29GL064N`, 8 MB)** al bus **Wishbone** de **LiteX**, resolviendo el arbitraje de los pines físicos compartidos en la placa **Gowin GW2AR-LV18EQ144**.

## Estructura del Repositorio

```text
FPGBC_cartucho_litex/
├── rtl/
│   ├── fram/                      # RTL original del controlador FRAM + fram_controller_litex.v
│   ├── flash/                     # RTL original del lector Flash/ROM (cart_memory.v)
│   └── cartridge_wb_bridge.v      # Puente Wishbone esclavo + árbitro/multiplexor de pines
├── litex/
│   ├── cartridge_litex.py         # Módulo LiteX (CartridgeMemoryController) con TSTriple
│   └── soc_example.py             # Ejemplo de conexión y mapeo de memoria en el SoC LiteX
├── sim/
│   ├── tb_cartridge_wb.v          # Testbench Wishbone con verificación de colisiones de bus
│   └── Makefile                   # Simulación automatizada con Icarus Verilog y GTKWave
├── constraints/
│   └── cartridge_litex.cst        # Archivo de restricciones de pines físicos unificado
└── docs/
    ├── esquematico_cartucho.pdf   # Esquemático hardware de la PCB del cartucho
    └── Diagrama_Bloques.png       # Arquitectura general del cartucho MBC5
```

## ¿Qué problema se resolvió y cómo funciona?

1. **Adaptación a Bus Wishbone (`rtl/cartridge_wb_bridge.v`):**
   - Los módulos originales estaban diseñados para señales nativas de FemtoRV32 (`mem_rstrb`, `mem_wmask`, `mem_rbusy`).
   - El puente convierte las direcciones de palabra de 32 bits de Wishbone (`wb_adr_i`) a direcciones de byte (`{wb_adr_i, 2'b00}`), mantiene en espera al procesador mientras la FSM realiza las 4 transferencias de 8 bits y genera un pulso `wb_ack_o` de **1 ciclo exacto** al finalizar.
2. **Arbitraje de Pines Compartidos (`A[15:0]` y `D[7:0]`):**
   - En la PCB del cartucho, ambos chips comparten las líneas de dirección `cart_addr[15:0]` y el bus de datos `cart_data[7:0]`.
   - `cartridge_wb_bridge.v` multiplexa todas las salidas hacia los pines físicos según qué región de memoria esté activa (`sel_fram` vs `sel_flash`), manteniendo `cart_cs_n = 1` y `cart_wr_n = 1` cuando se lee la Flash.
3. **Manejo seguro del Tri-Estado (`litex/cartridge_litex.py`):**
   - Se creó `fram_controller_litex.v` exponiendo `d_in`, `d_out` y `d_oe` por separado para que LiteX instancie el buffer bidireccional `TSTriple(8)` en el nivel superior de la FPGA.

## Validación antes de subir a la placa

### 1. Simulación RTL en Icarus Verilog
Ejecuta la simulación desde la carpeta `sim/`:
```bash
cd sim
make
```
El testbench (`tb_cartridge_wb.v`) verifica automáticamente:
- Escritura de palabras de 32 bits en FRAM (`0xCAFEBABE`).
- Lectura consecutiva desde FRAM y luego desde Flash.
- Que `cart_wr_n` y `cart_rd_n` nunca bajen al mismo tiempo y que `cart_data_oe` permanezca en `0` durante accesos a la Flash.

Para inspeccionar las ondas en GTKWave:
```bash
make wave
```

### 2. Integración en tu proyecto LiteX
1. Copia la carpeta `FPGBC_cartucho_litex` dentro de tu espacio de trabajo de LiteX.
2. Importa `CartridgeMemoryController` desde `litex/cartridge_litex.py` siguiendo `litex/soc_example.py`:
   - **Flash/ROM:** Mapeada en `0x20000000` (`mode="r"`, `cached=True`).
   - **FRAM:** Mapeada en `0x30000000` (`mode="rw"`, `cached=False` para evitar retención en caché).
3. Compila el gateware en LiteX y verifica en el reporte `.pin` que los pines coincidan con `constraints/cartridge_litex.cst`.

## Subir a tu propio repositorio en GitHub

```bash
cd FPGBC_cartucho_litex
git init
git add .
git commit -m "feat: puente Wishbone, arbitraje de pines y wrapper LiteX para FRAM y Flash"
git branch -M main
git remote add origin https://github.com/<tu-usuario>/FPGBC_cartucho_litex.git
git push -u origin main
```
