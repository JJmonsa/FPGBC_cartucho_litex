INC_FRAM  = -I../rtl/fram
RTL_FRAM  = ../rtl/fram/fram_controller_litex.v \
            ../rtl/fram/fram_fsm.v \
            ../rtl/fram/fram_addr_mapper.v \
            ../rtl/fram/fram_addr_out.v \
            ../rtl/fram/fram_bank_selector.v \
            ../rtl/fram/fram_byte_counter.v \
            ../rtl/fram/fram_data_reg.v \
            ../rtl/fram/fram_dq_mux.v \
            ../rtl/fram/fram_req_reg.v \
            ../rtl/fram/fram_timer.v

RTL_FLASH = $(wildcard ../rtl/flash/*.v)
BRIDGE    = ../rtl/cartridge_wb_bridge.v
TB        = tb_cartridge_wb.v

all: sim

sim:
	iverilog $(INC_FRAM) -o sim_cartridge.vvp $(RTL_FRAM) $(RTL_FLASH) $(BRIDGE) $(TB)
	vvp sim_cartridge.vvp

wave:
	gtkwave sim_cartridge.vcd &

clean:
	rm -f *.vvp *.vcd
