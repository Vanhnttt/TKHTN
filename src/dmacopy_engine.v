`timescale 1ns / 1ps
module dmacopy_engine #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 8,
    parameter DEPTH      = (1 << ADDR_WIDTH)
)(
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire                  start_pulse,
    input  wire                  soft_rst,
    input  wire [1:0]            cfg_mode,
    input  wire                  cfg_dir,
    input  wire [31:0]           cfg_src_addr,
    input  wire [31:0]           cfg_dst_addr,
    input  wire [31:0]           cfg_length,

    output wire                  busy,
    output reg                   done_pulse,
    output reg                   err_range_pulse,
    output reg                   match_flag,
    output reg  [31:0]           mismatch_cnt,
    output reg  [31:0]           first_err_idx,
    output reg  [31:0]           cycle_cnt,

    output reg                   b0_en,
    output reg                   b0_we,
    output reg  [ADDR_WIDTH-1:0] b0_addr,
    output reg  [DATA_WIDTH-1:0] b0_din,
    input  wire [DATA_WIDTH-1:0] b0_dout,

    output reg                   b1_en,
    output reg                   b1_we,
    output reg  [ADDR_WIDTH-1:0] b1_addr,
    output reg  [DATA_WIDTH-1:0] b1_din,
    input  wire [DATA_WIDTH-1:0] b1_dout
);

    localparam [1:0] MODE_COPY        = 2'b00;
    localparam [1:0] MODE_COMPARE     = 2'b01;
    localparam [1:0] MODE_COPY_VERIFY = 2'b10;

    localparam [2:0] ST_IDLE       = 3'd0;
    localparam [2:0] ST_COPY_PRIME = 3'd1;
    localparam [2:0] ST_COPY_RUN   = 3'd2;
    localparam [2:0] ST_CMP_PRIME  = 3'd3;
    localparam [2:0] ST_CMP_RUN    = 3'd4;
    localparam [2:0] ST_DONE       = 3'd5;

    reg [2:0]            state;
    reg [1:0]            r_mode;
    reg                  r_dir;
    reg [ADDR_WIDTH-1:0] r_src;
    reg [ADDR_WIDTH-1:0] r_dst;
    reg [ADDR_WIDTH:0]   r_len;
    reg [ADDR_WIDTH:0]   rd_idx;
    reg [ADDR_WIDTH:0]   op_idx;
    reg                  first_err_found;

    localparam [31:0] DEPTH_U32 = DEPTH;

    wire invalid_range = (cfg_length   == 32'd0)     ||
                         (cfg_length   >  DEPTH_U32) ||
                         (cfg_src_addr >= DEPTH_U32) ||
                         (cfg_dst_addr >= DEPTH_U32) ||
                         ((cfg_src_addr + cfg_length) > DEPTH_U32) ||
                         ((cfg_dst_addr + cfg_length) > DEPTH_U32);

    wire invalid_mode  = (cfg_mode == 2'b11);

    assign busy = (state != ST_IDLE);

    wire [ADDR_WIDTH-1:0] src_addr_cur = r_src + rd_idx[ADDR_WIDTH-1:0];
    wire [ADDR_WIDTH-1:0] dst_addr_wr  = r_dst + op_idx[ADDR_WIDTH-1:0];
    wire [ADDR_WIDTH-1:0] dst_addr_rd  = r_dst + rd_idx[ADDR_WIDTH-1:0];
    wire                  rd_valid     = (rd_idx < r_len);

    always @(*) begin
        b0_en   = 1'b0;
        b0_we   = 1'b0;
        b0_addr = {ADDR_WIDTH{1'b0}};
        b0_din  = {DATA_WIDTH{1'b0}};

        b1_en   = 1'b0;
        b1_we   = 1'b0;
        b1_addr = {ADDR_WIDTH{1'b0}};
        b1_din  = {DATA_WIDTH{1'b0}};

        case (state)
            ST_COPY_PRIME: begin
                if (r_dir == 1'b0) begin
                    b0_en   = 1'b1;
                    b0_we   = 1'b0;
                    b0_addr = src_addr_cur;
                end else begin
                    b1_en   = 1'b1;
                    b1_we   = 1'b0;
                    b1_addr = src_addr_cur;
                end
            end

            ST_COPY_RUN: begin
                if (r_dir == 1'b0) begin
                    b0_en   = rd_valid;
                    b0_we   = 1'b0;
                    b0_addr = src_addr_cur;
                    b1_en   = 1'b1;
                    b1_we   = 1'b1;
                    b1_addr = dst_addr_wr;
                    b1_din  = b0_dout;
                end else begin
                    b1_en   = rd_valid;
                    b1_we   = 1'b0;
                    b1_addr = src_addr_cur;
                    b0_en   = 1'b1;
                    b0_we   = 1'b1;
                    b0_addr = dst_addr_wr;
                    b0_din  = b1_dout;
                end
            end

            ST_CMP_PRIME: begin
                b0_en = 1'b1;
                b0_we = 1'b0;
                b1_en = 1'b1;
                b1_we = 1'b0;
                if (r_dir == 1'b0) begin
                    b0_addr = src_addr_cur;
                    b1_addr = dst_addr_rd;
                end else begin
                    b1_addr = src_addr_cur;
                    b0_addr = dst_addr_rd;
                end
            end

            ST_CMP_RUN: begin
                b0_en = rd_valid;
                b0_we = 1'b0;
                b1_en = rd_valid;
                b1_we = 1'b0;
                if (r_dir == 1'b0) begin
                    b0_addr = src_addr_cur;
                    b1_addr = dst_addr_rd;
                end else begin
                    b1_addr = src_addr_cur;
                    b0_addr = dst_addr_rd;
                end
            end

            default: begin
            end
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n || soft_rst) begin
            state           <= ST_IDLE;
            r_mode          <= 2'b00;
            r_dir           <= 1'b0;
            r_src           <= {ADDR_WIDTH{1'b0}};
            r_dst           <= {ADDR_WIDTH{1'b0}};
            r_len           <= {(ADDR_WIDTH+1){1'b0}};
            rd_idx          <= {(ADDR_WIDTH+1){1'b0}};
            op_idx          <= {(ADDR_WIDTH+1){1'b0}};
            done_pulse      <= 1'b0;
            err_range_pulse <= 1'b0;
            match_flag      <= 1'b0;
            mismatch_cnt    <= 32'd0;
            first_err_idx   <= 32'd0;
            first_err_found <= 1'b0;
            cycle_cnt       <= 32'd0;
        end else begin
            done_pulse      <= 1'b0;
            err_range_pulse <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (start_pulse) begin
                        r_mode          <= cfg_mode;
                        r_dir           <= cfg_dir;
                        r_src           <= cfg_src_addr[ADDR_WIDTH-1:0];
                        r_dst           <= cfg_dst_addr[ADDR_WIDTH-1:0];
                        r_len           <= cfg_length[ADDR_WIDTH:0];
                        rd_idx          <= {(ADDR_WIDTH+1){1'b0}};
                        op_idx          <= {(ADDR_WIDTH+1){1'b0}};
                        match_flag      <= 1'b0;
                        mismatch_cnt    <= 32'd0;
                        first_err_idx   <= 32'd0;
                        first_err_found <= 1'b0;
                        cycle_cnt       <= 32'd0;

                        if (invalid_range || invalid_mode) begin
                            err_range_pulse <= 1'b1;
                            done_pulse      <= 1'b1;
                            state           <= ST_IDLE;
                        end else if (cfg_mode == MODE_COMPARE) begin
                            state <= ST_CMP_PRIME;
                        end else begin
                            state <= ST_COPY_PRIME;
                        end
                    end
                end

                ST_COPY_PRIME: begin
                    rd_idx    <= {{ADDR_WIDTH{1'b0}}, 1'b1};
                    op_idx    <= {(ADDR_WIDTH+1){1'b0}};
                    cycle_cnt <= cycle_cnt + 32'd1;
                    state     <= ST_COPY_RUN;
                end

                ST_COPY_RUN: begin
                    cycle_cnt <= cycle_cnt + 32'd1;
                    if (op_idx == (r_len - 1'b1)) begin
                        if (r_mode == MODE_COPY_VERIFY) begin
                            rd_idx <= {(ADDR_WIDTH+1){1'b0}};
                            op_idx <= {(ADDR_WIDTH+1){1'b0}};
                            state  <= ST_CMP_PRIME;
                        end else begin
                            state  <= ST_DONE;
                        end
                    end else begin
                        op_idx <= op_idx + 1'b1;
                        if (rd_valid) begin
                            rd_idx <= rd_idx + 1'b1;
                        end
                    end
                end

                ST_CMP_PRIME: begin
                    rd_idx    <= {{ADDR_WIDTH{1'b0}}, 1'b1};
                    op_idx    <= {(ADDR_WIDTH+1){1'b0}};
                    cycle_cnt <= cycle_cnt + 32'd1;
                    state     <= ST_CMP_RUN;
                end

                ST_CMP_RUN: begin
                    cycle_cnt <= cycle_cnt + 32'd1;
                    if (b0_dout != b1_dout) begin
                        mismatch_cnt <= mismatch_cnt + 32'd1;
                        if (!first_err_found) begin
                            first_err_found <= 1'b1;
                            first_err_idx   <= {{(31-ADDR_WIDTH){1'b0}}, op_idx};
                        end
                    end

                    if (op_idx == (r_len - 1'b1)) begin
                        state <= ST_DONE;
                    end else begin
                        op_idx <= op_idx + 1'b1;
                        if (rd_valid) begin
                            rd_idx <= rd_idx + 1'b1;
                        end
                    end
                end

                ST_DONE: begin
                    if (r_mode == MODE_COMPARE || r_mode == MODE_COPY_VERIFY) begin
                        match_flag <= (mismatch_cnt == 32'd0);
                    end else begin
                        match_flag <= 1'b0;
                    end
                    done_pulse <= 1'b1;
                    state      <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
