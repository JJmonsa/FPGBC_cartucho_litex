`timescale 1ns/1ps
module cart_memory #(
    parameter integer WAIT_CYCLES = 16
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        cs,
    input  wire        rd,
    input  wire [22:0] addr,
    output reg  [31:0] d_out,
    output wire        rbusy,
    input  wire [7:0]  cart_data_i,
    output reg  [7:0]  cart_data_o,
    output reg         cart_data_oe,
    output reg  [15:0] cart_addr,
    output reg         cart_wr_n,
    output wire        read_enable,
    output reg         cart_data_dir
);
    localparam [3:0]
        IDLE=0, BANK_LO_SETUP=1, BANK_LO_PULSE=2, BANK_LO_HOLD=3,
        BANK_HI_SETUP=4, BANK_HI_PULSE=5, BANK_HI_HOLD=6,
        ISSUE=7, WAIT_BUSY=8, WAIT_DONE=9, RESPONSE=10;

    reg [3:0]  state;
    reg [22:0] saved_addr;
    reg [8:0]  current_bank;
    reg        bank_valid;
    reg [3:0]  mbc_timer;

    wire request = cs && rd;
    wire reader_busy;
    wire [31:0] reader_data;
    wire [15:0] reader_addr_out;
    wire        reader_re;

    wire [8:0] target_bank  = addr[22:14];
    wire       is_bank0     = (target_bank == 9'd0);
    wire       need_bank_sw = (!is_bank0) && (!bank_valid || (target_bank != current_bank));

    assign rbusy = !reset && ((state == IDLE && request) || (state != IDLE && state != RESPONSE));
    wire [15:0] phys_read_addr = {1'b0, !is_bank0, reader_addr_out[13:0]};

    always @* begin
        cart_data_o = 8'h00; cart_data_oe = 1'b0; cart_wr_n = 1'b1;
        cart_data_dir = 1'b1; cart_addr = phys_read_addr;
        case (state)
            BANK_LO_SETUP: begin cart_addr=16'h2000; cart_data_o=current_bank[7:0]; cart_data_oe=1'b1; cart_data_dir=1'b0; cart_wr_n=1'b1; end
            BANK_LO_PULSE: begin cart_addr=16'h2000; cart_data_o=current_bank[7:0]; cart_data_oe=1'b1; cart_data_dir=1'b0; cart_wr_n=1'b0; end
            BANK_LO_HOLD:  begin cart_addr=16'h2000; cart_data_o=current_bank[7:0]; cart_data_oe=1'b1; cart_data_dir=1'b0; cart_wr_n=1'b1; end
            BANK_HI_SETUP: begin cart_addr=16'h3000; cart_data_o={7'b0,current_bank[8]}; cart_data_oe=1'b1; cart_data_dir=1'b0; cart_wr_n=1'b1; end
            BANK_HI_PULSE: begin cart_addr=16'h3000; cart_data_o={7'b0,current_bank[8]}; cart_data_oe=1'b1; cart_data_dir=1'b0; cart_wr_n=1'b0; end
            BANK_HI_HOLD:  begin cart_addr=16'h3000; cart_data_o={7'b0,current_bank[8]}; cart_data_oe=1'b1; cart_data_dir=1'b0; cart_wr_n=1'b1; end
            default: ;
        endcase
    end

    assign read_enable = (state == ISSUE || state == WAIT_BUSY || state == WAIT_DONE) ? reader_re : 1'b0;

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE; saved_addr <= 0; d_out <= 0;
            current_bank <= 9'd1; bank_valid <= 0; mbc_timer <= 0;
        end else begin
            case (state)
                IDLE: if (request) begin
                    saved_addr <= {addr[22:2], 2'b00};
                    if (need_bank_sw) begin
                        current_bank <= target_bank; bank_valid <= 1'b1;
                        mbc_timer <= 4'd6; state <= BANK_LO_SETUP;
                    end else state <= ISSUE;
                end
                BANK_LO_SETUP: if (mbc_timer==0) begin mbc_timer<=4'd6; state<=BANK_LO_PULSE; end else mbc_timer<=mbc_timer-1'b1;
                BANK_LO_PULSE: if (mbc_timer==0) begin mbc_timer<=4'd4; state<=BANK_LO_HOLD;  end else mbc_timer<=mbc_timer-1'b1;
                BANK_LO_HOLD:  if (mbc_timer==0) begin mbc_timer<=4'd6; state<=BANK_HI_SETUP; end else mbc_timer<=mbc_timer-1'b1;
                BANK_HI_SETUP: if (mbc_timer==0) begin mbc_timer<=4'd6; state<=BANK_HI_PULSE; end else mbc_timer<=mbc_timer-1'b1;
                BANK_HI_PULSE: if (mbc_timer==0) begin mbc_timer<=4'd4; state<=BANK_HI_HOLD;  end else mbc_timer<=mbc_timer-1'b1;
                BANK_HI_HOLD:  if (mbc_timer==0) state <= ISSUE; else mbc_timer <= mbc_timer-1'b1;
                ISSUE: state <= WAIT_BUSY;
                WAIT_BUSY: if (reader_busy) state <= WAIT_DONE;
                WAIT_DONE: if (!reader_busy) begin
                    d_out <= {reader_data[7:0], reader_data[15:8], reader_data[23:16], reader_data[31:24]};
                    state <= RESPONSE;
                end
                RESPONSE: if (!rd) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    arreglobitscpu #(.WAIT_CYCLES(WAIT_CYCLES)) reader (
        .CLK(clk), .RST(reset), .MEM_RSTRB(state == ISSUE),
        .DIR_MEM_IN({2'b00, saved_addr[13:0]}), .CS(1'b1), .DATA_C(cart_data_i),
        .MEM_RBUSY(reader_busy), .DATA_P(reader_data), .DIR_MEM_OUT(reader_addr_out),
        .CS_CART(), .RE_CART(reader_re), .RE()
    );
endmodule
