`timescale 1ns / 1ps

// Puente Wishbone Esclavo + Árbitro de Pines para Cartucho FPGBC (FRAM + Flash/ROM)
// Adapta fram_controller_litex (FemtoRV nativo) y cart_memory (lector Flash) al bus Wishbone de LiteX.
module cartridge_wb_bridge #(
    parameter integer FLASH_WAIT_CYCLES = 16
) (
    input  wire        clk,
    input  wire        rst,

    // --- Interfaz Wishbone Esclavo (32 bits, direccionamiento por palabra) ---
    input  wire [29:0] wb_adr_i,
    input  wire [31:0] wb_dat_i,
    output reg  [31:0] wb_dat_o,
    input  wire [3:0]  wb_sel_i,
    input  wire        wb_cyc_i,
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    output reg         wb_ack_o,

    // --- Selección de región decodificada desde LiteX ---
    input  wire        sel_flash,
    input  wire        sel_fram,

    // --- Pines físicos compartidos del conector del cartucho (Gowin GW2AR-LV18EQ144) ---
    output wire [15:0] cart_addr,
    input  wire [7:0]  cart_data_i,
    output wire [7:0]  cart_data_o,
    output wire        cart_data_oe,
    output wire        cart_clk,
    output wire        cart_wr_n,
    output wire        cart_rd_n,
    output wire        cart_cs_n,
    output wire        cart_cmd_oe,
    output wire        cart_data_dir
);

    wire wb_valid = wb_cyc_i && wb_stb_i;

    // =========================================================================
    // 1. Adaptación de señales hacia FRAM Controller (128 KB -> 17 bits de byte)
    // =========================================================================
    wire [16:0] fram_byte_addr = {wb_adr_i[14:0], 2'b00};
    wire        fram_req       = wb_valid && sel_fram && !wb_ack_o;
    wire [3:0]  fram_wmask     = (fram_req && wb_we_i)  ? wb_sel_i : 4'b0000;
    wire        fram_rstrb     = (fram_req && !wb_we_i) ? 1'b1     : 1'b0;

    wire [31:0] fram_rdata;
    wire        fram_rbusy;
    wire        fram_wbusy;
    wire [15:0] fram_addr_out;
    wire [7:0]  fram_d_out;
    wire        fram_d_oe;
    wire        fram_wr_n;
    wire        fram_rd_n;
    wire        fram_cs_n;
    wire        fram_cmd_oe;
    wire        fram_data_dir;

    reg fram_active;
    always @(posedge clk) begin
        if (rst)
            fram_active <= 1'b0;
        else if (fram_req && !fram_active)
            fram_active <= 1'b1;
        else if (wb_ack_o)
            fram_active <= 1'b0;
    end

    wire fram_busy = fram_rbusy || fram_wbusy;
    wire fram_done = fram_active && !fram_busy && !fram_req;

    fram_controller_litex u_fram (
        .clk       (clk),
        .rst       (rst),
        .mem_addr  (fram_byte_addr),
        .mem_wdata (wb_dat_i),
        .mem_wmask (fram_wmask),
        .mem_rstrb (fram_rstrb),
        .mem_rdata (fram_rdata),
        .mem_rbusy (fram_rbusy),
        .mem_wbusy (fram_wbusy),
        .addr      (fram_addr_out),
        .d_in      (cart_data_i),
        .d_out     (fram_d_out),
        .d_oe      (fram_d_oe),
        .wr_n      (fram_wr_n),
        .rd_n      (fram_rd_n),
        .cs_n      (fram_cs_n),
        .cmd_oe    (fram_cmd_oe),
        .data_dir  (fram_data_dir)
    );

    // =========================================================================
    // 2. Adaptación de señales hacia Flash/ROM Reader (cart_memory)
    // =========================================================================
    wire [13:0] flash_byte_addr = {wb_adr_i[11:0], 2'b00};
    wire        flash_req       = wb_valid && sel_flash && !wb_we_i && !wb_ack_o;

    wire [31:0] flash_rdata;
    wire        flash_rbusy;
    wire [15:0] flash_addr_out;
    wire        flash_read_en;

    reg flash_active;
    always @(posedge clk) begin
        if (rst)
            flash_active <= 1'b0;
        else if (flash_req && !flash_active)
            flash_active <= 1'b1;
        else if (wb_ack_o)
            flash_active <= 1'b0;
    end

    wire flash_done = flash_active && !flash_rbusy && !flash_req;

    cart_memory #(
        .WAIT_CYCLES(FLASH_WAIT_CYCLES)
    ) u_flash (
        .clk         (clk),
        .reset       (rst),
        .cs          (sel_flash && wb_valid),
        .rd          (flash_req || flash_active),
        .addr        (flash_byte_addr),
        .d_out       (flash_rdata),
        .rbusy       (flash_rbusy),
        .cart_data   (cart_data_i),
        .cart_addr   (flash_addr_out),
        .read_enable (flash_read_en)
    );

    // =========================================================================
    // 3. Arbitraje y Multiplexación de Pines Físicos (Sin colisiones)
    // =========================================================================
    assign cart_clk      = 1'b0;
    assign cart_addr     = sel_fram ? fram_addr_out : flash_addr_out;
    assign cart_data_o   = fram_d_out;
    assign cart_data_oe  = sel_fram ? fram_d_oe     : 1'b0;
    assign cart_wr_n     = sel_fram ? fram_wr_n     : 1'b1;
    assign cart_cs_n     = sel_fram ? fram_cs_n     : 1'b1; // /CS en conector selecciona FRAM
    assign cart_rd_n     = sel_fram ? fram_rd_n     : (!flash_read_en);
    assign cart_cmd_oe   = sel_fram ? fram_cmd_oe   : (!rst);
    assign cart_data_dir = sel_fram ? fram_data_dir : 1'b1; // 1 = hacia FPGA en lectura Flash

    // =========================================================================
    // 4. Generación de ACK Wishbone (pulso de 1 ciclo al terminar operación)
    // =========================================================================
    always @(posedge clk) begin
        if (rst) begin
            wb_ack_o <= 1'b0;
            wb_dat_o <= 32'd0;
        end else begin
            wb_ack_o <= 1'b0;
            if (wb_valid && !wb_ack_o) begin
                if (sel_fram && fram_done) begin
                    wb_dat_o <= fram_rdata;
                    wb_ack_o <= 1'b1;
                end else if (sel_flash && (flash_done || wb_we_i)) begin
                    // Si intentan escribir en Flash (solo lectura), responde ACK inmediato sin alterar nada
                    wb_dat_o <= flash_rdata;
                    wb_ack_o <= 1'b1;
                end
            end
        end
    end

endmodule
