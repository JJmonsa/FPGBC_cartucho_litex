import os
from migen import *
from litex.gen import *
from litex.soc.interconnect import wishbone


class CartridgeMemoryController(LiteXModule):
    """
    Wrapper LiteX (Bus Wishbone) para el cartucho FPGBC.
    Integra el controlador FRAM (lectura/escritura) y el lector Flash/ROM (solo lectura)
    arbitrando los pines físicos compartidos en la FPGA Gowin GW2AR-LV18EQ144.
    """
    def __init__(self, platform, pads, flash_wait_cycles=16):
        self.bus_flash = wishbone.Interface(data_width=32, adr_width=30)
        self.bus_fram  = wishbone.Interface(data_width=32, adr_width=30)

        # Tri-estado físico para el bus de datos bidireccional D[7:0]
        dq_t = TSTriple(8)
        self.specials += dq_t.get_tristate(pads.data)

        sel_flash = self.bus_flash.cyc & self.bus_flash.stb
        sel_fram  = self.bus_fram.cyc  & self.bus_fram.stb

        wb_adr   = Signal(30)
        wb_dat_w = Signal(32)
        wb_sel   = Signal(4)
        wb_we    = Signal()
        wb_dat_r = Signal(32)
        wb_ack   = Signal()

        self.comb += [
            If(sel_fram,
                wb_adr.eq(self.bus_fram.adr),
                wb_dat_w.eq(self.bus_fram.dat_w),
                wb_sel.eq(self.bus_fram.sel),
                wb_we.eq(self.bus_fram.we),
            ).Else(
                wb_adr.eq(self.bus_flash.adr),
                wb_dat_w.eq(0),
                wb_sel.eq(self.bus_flash.sel),
                wb_we.eq(0),
            ),
            self.bus_fram.dat_r.eq(wb_dat_r),
            self.bus_fram.ack.eq(wb_ack & sel_fram),
            self.bus_flash.dat_r.eq(wb_dat_r),
            self.bus_flash.ack.eq(wb_ack & sel_flash),
        ]

        self.specials += Instance("cartridge_wb_bridge",
            p_FLASH_WAIT_CYCLES = flash_wait_cycles,
            i_clk           = ClockSignal("sys"),
            i_rst           = ResetSignal("sys"),
            i_wb_adr_i      = wb_adr,
            i_wb_dat_i      = wb_dat_w,
            o_wb_dat_o      = wb_dat_r,
            i_wb_sel_i      = wb_sel,
            i_wb_cyc_i      = sel_flash | sel_fram,
            i_wb_stb_i      = sel_flash | sel_fram,
            i_wb_we_i       = wb_we,
            o_wb_ack_o      = wb_ack,
            i_sel_flash     = sel_flash,
            i_sel_fram      = sel_fram,
            o_cart_addr     = pads.addr,
            i_cart_data_i   = dq_t.i,
            o_cart_data_o   = dq_t.o,
            o_cart_data_oe  = dq_t.oe,
            o_cart_clk      = pads.clk,
            o_cart_wr_n     = pads.wr_n,
            o_cart_rd_n     = pads.rd_n,
            o_cart_cs_n     = pads.cs_n,
            o_cart_cmd_oe   = pads.cmd_oe,
            o_cart_data_dir = pads.data_dir,
        )

        # Registrar fuentes Verilog automáticamente
        base_rtl = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "rtl"))
        platform.add_verilog_include_path(os.path.join(base_rtl, "fram"))
        platform.add_source(os.path.join(base_rtl, "cartridge_wb_bridge.v"))

        fram_files = [
            "fram_controller_litex.v", "fram_fsm.v", "fram_addr_mapper.v",
            "fram_addr_out.v", "fram_bank_selector.v", "fram_byte_counter.v",
            "fram_data_reg.v", "fram_dq_mux.v", "fram_req_reg.v", "fram_timer.v"
        ]
        for f in fram_files:
            platform.add_source(os.path.join(base_rtl, "fram", f))

        flash_files = [
            "cart_memory.v", "controller.v", "address_generator.v",
            "arreglobitscpu.v", "byte_comparator.v", "byte_counter.v",
            "rcv_data_register.v"
        ]
        for f in flash_files:
            platform.add_source(os.path.join(base_rtl, "flash", f))
