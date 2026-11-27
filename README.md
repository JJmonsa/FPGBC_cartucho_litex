# FPGBC Cartucho — Integración Wishbone en LiteX

Repositorio con la adaptación completa de los controladores de memoria **FRAM (`FM28V100`, 128 KB)** y **Flash/ROM (`S29GL064N`, 8 MB)** al bus **Wishbone** de **LiteX**, resolviendo el arbitraje de los pines físicos compartidos en la placa **Gowin GW2AR-LV18EQ144**.

## Estructura del Repositorio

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

---

## Arquitectura e Implementación Paso a Paso

### Paso 1: Entender el mapa de pines compartidos (El conflicto físico)
En la PCB del cartucho (`docs/esquematico_cartucho.pdf`) y en los archivos de restricciones de la FPGA (`constraints/cartridge_litex.cst`), los chips de **FRAM** y **Flash/ROM** comparten físicamente los buses de direcciones y datos:

| Señal física en la FPGA | Uso en FRAM (`FM28V100`) | Uso en Flash / ROM (`S29GL064N`) | ¿Se comparte? |
| :--- | :--- | :--- | :--- |
| **`cart_addr[15:0]`** | Direcciones `A0..A15` | Direcciones `A0..A15` | **Sí (Conflicto)** |
| **`cart_data[7:0]`** | Bus bidireccional (`DQ0..DQ7`) | Bus de datos de lectura (`DQ0..DQ7`) | **Sí (Conflicto)** |
| **`cart_cs_n`** (`/CS`) | Chip Enable FRAM (activo en bajo) | Inactivo (`1`) | No (exclusivo FRAM) |
| **`cart_wr_n`** (`/WR`) | Write Enable FRAM (activo en bajo) | Inactivo (`1`, solo lectura) | No |
| **`cart_rd_n`** (`/RD`) | Output Enable FRAM (activo en bajo) | Output Enable Flash (activo en bajo) | Compartido con arbitraje |
| **`cart_cmd_oe`** | Habilitación buffer de control | Habilitación buffer de control | Compartido con arbitraje |
| **`cart_data_dir`** | Sentido del transceptor (`0`=FPGA->Cart, `1`=Cart->FPGA) | Fijo en `1` (Cart->FPGA) | Compartido con arbitraje |

Para evitar contención eléctrica en `cart_data[7:0]`, se creó `rtl/fram/fram_controller_litex.v`, separando el puerto bidireccional en tres señales unidireccionales (`d_in`, `d_out`, `d_oe`) que se conectan a un buffer tri-estado físico en el nivel superior de LiteX.

### Paso 2: Crear el árbitro/multiplexor y puente en Verilog (`rtl/cartridge_wb_bridge.v`)
En lugar de alterar la lógica interna de `fram_controller` o `cart_memory`, se creó `rtl/cartridge_wb_bridge.v` para envolver ambos módulos y arbitrar las líneas físicas según qué región esté seleccionada (`sel_fram` frente a `sel_flash`):
- Cuando `sel_fram = 1`, los pines externos (`cart_addr`, `cart_wr_n`, `cart_rd_n`, `cart_cs_n`, `cart_data_dir`) son conducidos por `u_fram` (`fram_controller_litex`).
- Cuando `sel_flash = 1`, los pines externos son conducidos por `u_flash` (`cart_memory`), manteniendo `cart_cs_n = 1`, `cart_wr_n = 1` y `cart_data_oe = 0` (alta impedancia en salida).

### Paso 3: Adaptar el protocolo Wishbone al handshake de los controladores
Los módulos originales utilizaban la interfaz nativa de FemtoRV32 (`mem_rstrb`, `mem_wmask`, `mem_rbusy`, `mem_wbusy`). Dentro de `rtl/cartridge_wb_bridge.v` se realizó la conversión de protocolo:
1. **Conversión de direcciones (palabra a byte):** Wishbone direcciona palabras de 32 bits (`wb_adr_i`), mientras que ambos controladores direccionan bytes. Se desplaza la dirección 2 bits (`{wb_adr_i, 2'b00}`).
2. **Espera y pulso `ack` de 1 ciclo:** Como cada palabra de 32 bits requiere 4 transferencias de 8 bits en las FSM internas, `wb_ack_o` permanece en `0` mientras `fram_busy` o `flash_rbusy` estén activos, y genera un pulso de **1 ciclo exacto** cuando la operación concluye.

### Paso 4: Crear el Wrapper en Python para LiteX (`litex/cartridge_litex.py`)
La clase `CartridgeMemoryController(LiteXModule)` encapsula el puente Verilog en el ecosistema Migen/LiteX:
- Expone dos interfaces `wishbone.Interface(data_width=32, adr_width=30)` independientes (`bus_flash` y `bus_fram`).
- Instancia el primitive `TSTriple(8)` para controlar físicamente el bus bidireccional `pads.data`.
- Registra automáticamente todas las fuentes Verilog de `rtl/fram/`, `rtl/flash/` y `rtl/cartridge_wb_bridge.v` mediante `platform.add_source(...)`.

### Paso 5: Registrar las memorias en el SoC de LiteX (`litex/soc_example.py`)
En el script del SoC de LiteX se solicitan los pines `cartridge` y se mapean ambos buses en el espacio de direcciones del procesador:
- **Flash/ROM (`cart_flash`):** Mapeada en `0x20000000` (`mode="r"`, `cached=True`) para ejecución rápida de código.
- **FRAM (`cart_fram`):** Mapeada en `0x30000000` (`mode="rw"`, `cached=False`) para garantizar que cada escritura se almacene inmediatamente en la memoria no volátil sin quedar retenida en caché.

---

## Validación antes de subir a la placa

### 1. Simulación RTL en Icarus Verilog
Ejecuta la simulación desde la carpeta `sim/`:

    cd sim
    make

El testbench (`tb_cartridge_wb.v`) verifica automáticamente:
- Escritura de palabras de 32 bits en FRAM (`0xCAFEBABE`).
- Lectura consecutiva desde FRAM y luego desde Flash.
- Que `cart_wr_n` y `cart_rd_n` nunca bajen al mismo tiempo y que `cart_data_oe` permanezca en `0` durante accesos a la Flash.

Para inspeccionar las ondas en GTKWave:

    make wave

### 2. Integración en tu proyecto LiteX
1. Copia la carpeta `FPGBC_cartucho_litex` dentro de tu espacio de trabajo de LiteX.
2. Importa `CartridgeMemoryController` desde `litex/cartridge_litex.py` siguiendo `litex/soc_example.py`.
3. Compila el gateware en LiteX y verifica en el reporte `.pin` que los pines coincidan con `constraints/cartridge_litex.cst`.

## Subir a tu propio repositorio en GitHub

    cd FPGBC_cartucho_litex
    git init
    git add .
    git commit -m "feat: puente Wishbone, arbitraje de pines y wrapper LiteX para FRAM y Flash"
    git branch -M main
    git remote add origin [https://github.com/JJmonsa/FPGBC_cartucho_litex.git](https://github.com/JJmonsa/FPGBC_cartucho_litex.git)
    git push -u origin main
