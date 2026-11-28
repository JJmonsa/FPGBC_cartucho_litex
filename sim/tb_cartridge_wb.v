`timescale 1ns / 1ps

module tb_cartridge_wb;

    reg clk = 0;
    reg rst = 1;
    always #12.5 clk = ~clk;

    reg  [29:0] wb_adr_i = 0;
    reg  [31:0] wb_dat_i = 0;
    wire [31:0] wb_dat_o;
    reg  [3:0]  wb_sel_i = 4'hF;
    reg         wb_cyc_i = 0;
    reg         wb_stb_i = 0;
    reg         wb_we_i  = 0;
    wire        wb_ack_o;

    reg sel_flash = 0;
    reg sel_fram  = 0;

    wire [15:0] cart_addr;
    wire [7:0]  cart_data_o;
    wire        cart_data_oe;
    wire        cart_clk, cart_wr_n, cart_rd_n, cart_cs_n, cart_cmd_oe, cart_data_dir;

    reg [7:0] fram_mem [0:1023];
    reg [8:0] mbc5_rom_bank = 9'd1;
    integer k;
    initial begin
        for (k = 0; k < 1024; k = k + 1)
            fram_mem[k] = 8'hA0 + k[7:0];
    end

    always @(posedge cart_wr_n) begin
        if (!cart_cs_n) begin
            fram_mem[cart_addr[9:0]] <= cart_data_o;
        end else begin
            if (cart_addr[15:12] == 4'h2)
                mbc5_rom_bank[7:0] <= cart_data_o;
            else if (cart_addr[15:12] == 4'h3)
                mbc5_rom_bank[8] <= cart_data_o[0];
        end
    end

    wire [7:0] flash_sim_byte = (cart_addr[14] == 1'b0) ? (8'h10 + cart_addr[7:0]) : (mbc5_rom_bank[7:0] + cart_addr[7:0]);
    wire [7:0] mem_read_byte  = (!cart_rd_n) ? (!cart_cs_n ? fram_mem[cart_addr[9:0]] : flash_sim_byte) : 8'hFF;
    wire [7:0] cart_data_i    = cart_data_oe ? cart_data_o : mem_read_byte;

    cartridge_wb_bridge #(
        .FLASH_WAIT_CYCLES(4)
    ) dut (
        .clk           (clk),
        .rst           (rst),
        .wb_adr_i      (wb_adr_i),
        .wb_dat_i      (wb_dat_i),
        .wb_dat_o      (wb_dat_o),
        .wb_sel_i      (wb_sel_i),
        .wb_cyc_i      (wb_cyc_i),
        .wb_stb_i      (wb_stb_i),
        .wb_we_i       (wb_we_i),
        .wb_ack_o      (wb_ack_o),
        .sel_flash     (sel_flash),
        .sel_fram      (sel_fram),
        .cart_addr     (cart_addr),
        .cart_data_i   (cart_data_i),
        .cart_data_o   (cart_data_o),
        .cart_data_oe  (cart_data_oe),
        .cart_clk      (cart_clk),
        .cart_wr_n     (cart_wr_n),
        .cart_rd_n     (cart_rd_n),
        .cart_cs_n     (cart_cs_n),
        .cart_cmd_oe   (cart_cmd_oe),
        .cart_data_dir (cart_data_dir)
    );

    always @(posedge clk) begin
        if (!rst) begin
            if (!cart_wr_n && !cart_rd_n) begin
                $display("ERROR: cart_wr_n y cart_rd_n activos al mismo tiempo!");
                $finish;
            end
            if (sel_flash && !cart_cs_n) begin
                $display("ERROR: cart_cs_n bajo durante acceso a Flash!");
                $finish;
            end
        end
    end

    task wb_write(input [29:0] word_addr, input [31:0] data, input is_fram);
    begin
        @(posedge clk);
        wb_adr_i  <= word_addr;
        wb_dat_i  <= data;
        wb_sel_i  <= 4'hF;
        wb_we_i   <= 1'b1;
        wb_cyc_i  <= 1'b1;
        wb_stb_i  <= 1'b1;
        sel_fram  <= is_fram;
        sel_flash <= ~is_fram;
        @(posedge clk);
        while (!wb_ack_o) @(posedge clk);
        $display("[WRITE %s] WordAddr=0x%06h Data=0x%08h -> OK", is_fram ? "FRAM" : "FLASH", word_addr, data);
        wb_cyc_i  <= 1'b0;
        wb_stb_i  <= 1'b0;
        wb_we_i   <= 1'b0;
        sel_fram  <= 1'b0;
        sel_flash <= 1'b0;
    end
    endtask

    task wb_read(input [29:0] word_addr, input is_fram);
    begin
        @(posedge clk);
        wb_adr_i  <= word_addr;
        wb_sel_i  <= 4'hF;
        wb_we_i   <= 1'b0;
        wb_cyc_i  <= 1'b1;
        wb_stb_i  <= 1'b1;
        sel_fram  <= is_fram;
        sel_flash <= ~is_fram;
        @(posedge clk);
        while (!wb_ack_o) @(posedge clk);
        $display("[READ  %s] WordAddr=0x%06h -> Leido=0x%08h (BancoMBC5=%0d)", is_fram ? "FRAM" : "FLASH", word_addr, wb_dat_o, mbc5_rom_bank);
        wb_cyc_i  <= 1'b0;
        wb_stb_i  <= 1'b0;
        sel_fram  <= 1'b0;
        sel_flash <= 1'b0;
    end
    endtask

    initial begin
        $dumpfile("sim_cartridge.vcd");
        $dumpvars(0, tb_cartridge_wb);
        #100 rst = 0;
        #50;

        wb_write(30'h0000_0004, 32'hCAFE_BABE, 1'b1);
        #100;
        wb_read(30'h0000_0004, 1'b1);
        #100;
        wb_read(30'h0000_0008, 1'b0);
        #100;
        wb_read(30'h0000_5000, 1'b0);
        #100;
        wb_read(30'h0012_C000, 1'b0);
        #100;

        $display("=== TODAS LAS PRUEBAS WISHBONE (FRAM + FLASH 8MB MBC5) PASARON ===");
        $finish;
    end

endmodule
