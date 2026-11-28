# FPGBC Cartucho — Integración Wishbone en LiteX

Repositorio con la adaptación completa de los controladores de memoria **FRAM (`FM28V100`, 128 KB)** y **Flash/ROM (`S29GL064N`, 8 MB)** al bus **Wishbone** de **LiteX**, resolviendo el arbitraje de los pines físicos compartidos en la placa **Gowin GW2AR-LV18EQ144** y la conmutación automática de bancos **MBC5** para acceder a los **8 MB completos** de la Flash.

## Estructura del Repositorio

    FPGBC_cartucho_litex/
    ├── rtl/
    │   ├── fram/                      # RTL original del controlador FRAM + fram_controller_litex.v
    │   ├── flash/                     # RTL del lector Flash/ROM (cart_memory.v ampliado a 8 MB con MBC5)
    │   └── cartridge_wb_bridge.v      # Puente Wishbone esclavo + árbitro/multiplexor de pines
    ├── litex/
    │   ├── cartridge_litex.py         # Módulo LiteX (CartridgeMemoryController) con TSTriple
    │   └── soc_example.py             # Ejemplo de conexión y mapeo de memoria (8 MB Flash + 128 KB FRAM)
    ├── sim/
    │   ├── tb_cartridge_wb.v          # Testbench Wishbone (FRAM + Flash Banco 0, Banco 5 y Banco 300)
    │   └── Makefile                   # Simulación automatizada con Icarus Verilog y GTKWave
    ├── constraints/
    │   └── cartridge_litex.cst        # Archivo de restricciones de pines físicos unificado
    └── docs/
        ├── esquematico_cartucho.pdf   # Esquemático hardware de la PCB del cartucho
        └── Diagrama_Bloques.png       # Arquitectura general del cartucho MBC5

---

## Arquitectura del Sistema (Diagramas)

### 1. Arquitectura del Puente Wishbone y Arbitraje
```mermaid
flowchart LR
    CPU[CPU LiteX / SoC] -->|bus_flash 8MB| WRAP[CartridgeMemoryController<br/>cartridge_litex.py]
    CPU -->|bus_fram 128KB| WRAP
    WRAP --> BRIDGE[cartridge_wb_bridge.v<br/>Puente Wishbone + Árbitro]
    BRIDGE -->|sel_fram| FRAM[u_fram<br/>fram_controller_litex]
    BRIDGE -->|sel_flash| FLASH[u_flash<br/>cart_memory 8MB + MBC5]
    FRAM --> MUX[Multiplexor de Pines<br/>cart_addr / wr_n / rd_n / cs_n]
    FLASH --> MUX
    MUX --> PADS[Pines Físicos Cartucho<br/>Gowin GW2AR-LV18EQ144]
    BRIDGE <-->|TSTriple 8-bit| PADS
```

### 2. Mapa de Memoria en el SoC LiteX
```mermaid
block-beta
    columns 1
    A["0x20000000 - 0x207FFFFF : cart_flash (8 MB, mode='r', cached=True)<br/>• 0x20000000..0x20003FFF: Banco 0 fijo (lectura directa)<br/>• 0x20004000..0x207FFFFF: Bancos 1..511 (paginación automática MBC5 0x2000/0x3000)"]
    B["0x30000000 - 0x3001FFFF : cart_fram (128 KB, mode='rw', cached=False)<br/>• Bancos 0..15 de 8 KB (paginación automática MBC5 RAMB 0x4000)"]
```

---

## Arquitectura e Implementación Paso a Paso

### Paso 1: Entender el mapa de pines compartidos (El conflicto físico)
En la PCB del cartucho (`docs/esquematico_cartucho.pdf`) y en los archivos de restricciones de la FPGA (`constraints/cartridge_litex.cst`), los chips de **FRAM** y **Flash/ROM** comparten físicamente los buses de direcciones y datos:

| Señal física en la FPGA | Uso en FRAM (`FM28V100`) | Uso en Flash / ROM (`S29GL064N`) | ¿Se comparte? |
| :--- | :--- | :--- | :--- |
| **`cart_addr[15:0]`** | Direcciones `A0..A15` | Direcciones `A0..A15` y registros MBC5 (`0x2000`/`0x3000`) | **Sí (Conflicto)** |
| **`cart_data[7:0]`** | Bus bidireccional (`DQ0..DQ7`) | Lectura de datos + escritura de banco MBC5 | **Sí (Conflicto)** |
| **`cart_cs_n`** (`/CS`) | Chip Enable FRAM (`0` en acceso) | Siempre `1` (tanto en lectura ROM como en regs MBC5) | No (exclusivo FRAM) |
| **`cart_wr_n`** (`/WR`) | Write Enable FRAM | Pulso bajo solo al escribir banco MBC5 (`0x2000`/`0x3000`) | Compartido con arbitraje |
| **`cart_rd_n`** (`/RD`) | Output Enable FRAM | Output Enable Flash | Compartido con arbitraje |
| **`cart_cmd_oe`** | Habilitación buffer de control | Habilitación buffer de control | Compartido con arbitraje |
| **`cart_data_dir`** | Sentido del transceptor (`0`=FPGA->Cart, `1`=Cart->FPGA) | `0` al escribir banco MBC5, `1` al leer ROM | Compartido con arbitraje |

Para evitar contención eléctrica en `cart_data[7:0]`, se creó `rtl/fram/fram_controller_litex.v`, separando el puerto bidireccional en tres señales unidireccionales (`d_in`, `d_out`, `d_oe`) conectadas a un buffer tri-estado físico en el nivel superior de LiteX.

### Paso 2: Crear el árbitro/multiplexor y puente en Verilog (`rtl/cartridge_wb_bridge.v`)
Se creó `rtl/cartridge_wb_bridge.v` para envolver ambos módulos y arbitrar las líneas físicas según qué región esté seleccionada (`sel_fram` frente a `sel_flash`):
- Cuando `sel_fram = 1`, los pines externos (`cart_addr`, `cart_wr_n`, `cart_rd_n`, `cart_cs_n`, `cart_data_dir`) son conducidos por `u_fram` (`fram_controller_litex`).
- Cuando `sel_flash = 1`, los pines externos son conducidos por `u_flash` (`cart_memory`), manteniendo `cart_cs_n = 1` en todo momento.

### Paso 3: Adaptar el protocolo Wishbone y ampliar la Flash a 8 MB (`rtl/flash/cart_memory.v`)
1. **Acceso completo a los 8 MB (512 bancos de 16 KB):**
   - Se amplió el bus de dirección de `cart_memory.v` de 14 bits (16 KB) a **23 bits (`addr[22:0]`)**.
   - Si `addr < 0x4000` (Banco 0), lee directamente en `0x0000..0x3FFF`.
   - Si `addr >= 0x4000` (Bancos 1..511), calcula `target_bank = addr[22:14]` y, si cambió respecto al banco activo, escribe automáticamente `target_bank[7:0]` en `0x2000` y `target_bank[8]` en `0x3000` antes de leer la ventana `0x4000..0x7FFF`.
2. **Handshake Wishbone:**
   - Convierte direcciones de palabra de 32 bits (`wb_adr_i`) a byte (`{wb_adr_i, 2'b00}`) y genera un pulso `wb_ack_o` de **1 ciclo exacto** al terminar los 4 bytes.

### Paso 4: Crear el Wrapper en Python para LiteX (`litex/cartridge_litex.py`)
La clase `CartridgeMemoryController(LiteXModule)` encapsula el puente Verilog en Migen/LiteX:
- Expone dos interfaces `wishbone.Interface(data_width=32, adr_width=30)` independientes (`bus_flash` y `bus_fram`).
- Instancia `TSTriple(8)` para controlar físicamente el bus bidireccional `pads.data`.
- Registra automáticamente todas las fuentes Verilog mediante `platform.add_source(...)`.

### Paso 5: Registrar las memorias en el SoC de LiteX (`litex/soc_example.py`)
- **Flash/ROM (`cart_flash`):** Mapeada en `0x20000000` con tamaño **`0x00800000` (8 MB)** (`mode="r"`, `cached=True`).
- **FRAM (`cart_fram`):** Mapeada en `0x30000000` con tamaño **`0x00020000` (128 KB)** (`mode="rw"`, `cached=False`).

---

## Validación antes de subir a la placa

### 1. Simulación RTL en Icarus Verilog
Ejecuta la simulación desde la carpeta `sim/`:

    cd sim
    make

El testbench (`tb_cartridge_wb.v`) verifica automáticamente:
- Escritura y lectura de 32 bits en FRAM (`0xCAFEBABE`).
- Lectura en Banco 0 de Flash (`0x000020`), Banco 5 (`0x014000`) y Banco 300 (`0x4B0000`, probando el 9.º bit de banco MBC5).
- Que `cart_wr_n` y `cart_rd_n` nunca bajen al mismo tiempo y que `cart_cs_n` permanezca en `1` durante operaciones en Flash/MBC5.

Para inspeccionar las ondas en GTKWave:

    make wave

### 2. Integración en tu proyecto LiteX
1. Copia la carpeta `FPGBC_cartucho_litex` dentro de tu espacio de trabajo de LiteX.
2. Importa `CartridgeMemoryController` desde `litex/cartridge_litex.py` siguiendo `litex/soc_example.py`.
3. Compila el gateware en LiteX y verifica en el reporte `.pin` que los pines coincidan con `constraints/cartridge_litex.cst`.
