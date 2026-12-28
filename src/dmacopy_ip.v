`timescale 1ns / 1ps
module dmacopy_ip #(
    parameter C_S_AXI_DATA_WIDTH = 32,
    parameter C_S_AXI_ADDR_WIDTH = 12,
    parameter BRAM_ADDR_WIDTH    = 8
)(
    input  wire                            s_axi_aclk,
    input  wire                            s_axi_aresetn,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]   s_axi_awaddr,
    input  wire [2:0]                      s_axi_awprot,
    input  wire                            s_axi_awvalid,
    output wire                            s_axi_awready,

    input  wire [C_S_AXI_DATA_WIDTH-1:0]   s_axi_wdata,
    input  wire [C_S_AXI_DATA_WIDTH/8-1:0] s_axi_wstrb,
    input  wire                            s_axi_wvalid,
    output wire                            s_axi_wready,

    output wire [1:0]                      s_axi_bresp,
    output reg                             s_axi_bvalid,
    input  wire                            s_axi_bready,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]   s_axi_araddr,
    input  wire [2:0]                      s_axi_arprot,
    input  wire                            s_axi_arvalid,
    output wire                            s_axi_arready,

    output reg  [C_S_AXI_DATA_WIDTH-1:0]   s_axi_rdata,
    output wire [1:0]                      s_axi_rresp,
    output reg                             s_axi_rvalid,
    input  wire                            s_axi_rready,

    output wire                            irq
);

    localparam        DEPTH     = (1 << BRAM_ADDR_WIDTH);
    localparam [15:0] DEPTH_U16 = (16'd1 << BRAM_ADDR_WIDTH);
    localparam [31:0] IP_ID_VAL = {16'hDC01, DEPTH_U16};

    localparam [3:0] REG_CTRL          = 4'h0;
    localparam [3:0] REG_STATUS        = 4'h1;
    localparam [3:0] REG_SRC_ADDR      = 4'h2;
    localparam [3:0] REG_DST_ADDR      = 4'h3;
    localparam [3:0] REG_LENGTH        = 4'h4;
    localparam [3:0] REG_MISMATCH_CNT  = 4'h5;
    localparam [3:0] REG_FIRST_ERR_IDX = 4'h6;
    localparam [3:0] REG_CYCLE_CNT     = 4'h7;
    localparam [3:0] REG_IP_ID         = 4'h8;

    localparam [1:0] REGION_CSR   = 2'b00;
    localparam [1:0] REGION_BRAM0 = 2'b01;
    localparam [1:0] REGION_BRAM1 = 2'b10;

    reg  [1:0]  reg_mode;
    reg         reg_dir;
    reg         reg_irq_en;
    reg  [31:0] reg_src_addr;
    reg  [31:0] reg_dst_addr;
    reg  [31:0] reg_length;

    reg         flag_done;
    reg         flag_err_range;

    reg         start_pulse;
    reg         soft_rst_pulse;

    wire        eng_busy;
    wire        eng_done_pulse;
    wire        eng_err_range_pulse;
    wire        eng_match_flag;
    wire [31:0] eng_mismatch_cnt;
    wire [31:0] eng_first_err_idx;
    wire [31:0] eng_cycle_cnt;

    wire        ip_busy = eng_busy | start_pulse;

    assign irq = reg_irq_en & flag_done;

    reg         aw_captured;
    reg  [11:0] aw_addr_r;
    reg         w_captured;
    reg  [31:0] w_data_r;
    reg  [3:0]  w_strb_r;

    assign s_axi_awready = !aw_captured && !s_axi_bvalid;
    assign s_axi_wready  = !w_captured  && !s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;

    wire wr_commit = aw_captured && w_captured && !s_axi_bvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            aw_captured  <= 1'b0;
            aw_addr_r    <= 12'd0;
            w_captured   <= 1'b0;
            w_data_r     <= 32'd0;
            w_strb_r     <= 4'd0;
            s_axi_bvalid <= 1'b0;
        end else begin
            if (s_axi_awvalid && s_axi_awready) begin
                aw_captured <= 1'b1;
                aw_addr_r   <= s_axi_awaddr[11:0];
            end

            if (s_axi_wvalid && s_axi_wready) begin
                w_captured <= 1'b1;
                w_data_r   <= s_axi_wdata;
                w_strb_r   <= s_axi_wstrb;
            end

            if (wr_commit) begin
                aw_captured  <= 1'b0;
                w_captured   <= 1'b0;
                s_axi_bvalid <= 1'b1;
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    wire csr_wr_en = wr_commit && (aw_addr_r[11:10] == REGION_CSR) && (aw_addr_r[9:6] == 4'd0);

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            reg_mode       <= 2'b00;
            reg_dir        <= 1'b0;
            reg_irq_en     <= 1'b0;
            reg_src_addr   <= 32'd0;
            reg_dst_addr   <= 32'd0;
            reg_length     <= 32'd0;
            flag_done      <= 1'b0;
            flag_err_range <= 1'b0;
            start_pulse    <= 1'b0;
            soft_rst_pulse <= 1'b0;
        end else begin
            start_pulse    <= 1'b0;
            soft_rst_pulse <= 1'b0;

            if (eng_done_pulse) begin
                flag_done <= 1'b1;
            end
            if (eng_err_range_pulse) begin
                flag_err_range <= 1'b1;
            end

            if (csr_wr_en && (|w_strb_r)) begin
                case (aw_addr_r[5:2])
                    REG_CTRL: begin
                        if (w_data_r[4]) begin
                            soft_rst_pulse <= 1'b1;
                            flag_done      <= 1'b0;
                            flag_err_range <= 1'b0;
                        end else begin
                            if (!ip_busy) begin
                                reg_mode <= w_data_r[2:1];
                                reg_dir  <= w_data_r[3];
                                if (w_data_r[0]) begin
                                    start_pulse    <= 1'b1;
                                    flag_done      <= 1'b0;
                                    flag_err_range <= 1'b0;
                                end
                            end
                            reg_irq_en <= w_data_r[5];
                        end
                    end

                    REG_STATUS: begin
                        if (w_data_r[1]) flag_done      <= 1'b0;
                        if (w_data_r[3]) flag_err_range <= 1'b0;
                    end

                    REG_SRC_ADDR: begin
                        if (!ip_busy) reg_src_addr <= w_data_r;
                    end

                    REG_DST_ADDR: begin
                        if (!ip_busy) reg_dst_addr <= w_data_r;
                    end

                    REG_LENGTH: begin
                        if (!ip_busy) reg_length <= w_data_r;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end

    localparam [1:0] RD_IDLE = 2'd0;
    localparam [1:0] RD_WAIT = 2'd1;
    localparam [1:0] RD_RESP = 2'd2;

    reg  [1:0]  rd_state;
    reg  [11:0] ar_addr_r;

    assign s_axi_arready = (rd_state == RD_IDLE) && !wr_commit;
    assign s_axi_rresp   = 2'b00;

    wire ar_fire = s_axi_arvalid && s_axi_arready;

    reg [31:0] csr_rdata;
    always @(*) begin
        if (s_axi_araddr[9:6] != 4'd0) begin
            csr_rdata = 32'd0;
        end else begin
            case (s_axi_araddr[5:2])
                REG_CTRL:          csr_rdata = {26'd0, reg_irq_en, 1'b0, reg_dir, reg_mode, 1'b0};
                REG_STATUS:        csr_rdata = {28'd0, flag_err_range, eng_match_flag, flag_done, ip_busy};
                REG_SRC_ADDR:      csr_rdata = reg_src_addr;
                REG_DST_ADDR:      csr_rdata = reg_dst_addr;
                REG_LENGTH:        csr_rdata = reg_length;
                REG_MISMATCH_CNT:  csr_rdata = eng_mismatch_cnt;
                REG_FIRST_ERR_IDX: csr_rdata = eng_first_err_idx;
                REG_CYCLE_CNT:     csr_rdata = eng_cycle_cnt;
                REG_IP_ID:         csr_rdata = IP_ID_VAL;
                default:           csr_rdata = 32'd0;
            endcase
        end
    end

    wire                       b0_en_a;
    wire                       b0_we_a;
    wire [BRAM_ADDR_WIDTH-1:0] b0_addr_a;
    wire [31:0]                b0_din_a;
    wire [31:0]                b0_dout_a;

    wire                       b1_en_a;
    wire                       b1_we_a;
    wire [BRAM_ADDR_WIDTH-1:0] b1_addr_a;
    wire [31:0]                b1_din_a;
    wire [31:0]                b1_dout_a;

    wire wr_b0 = wr_commit && !ip_busy && (aw_addr_r[11:10] == REGION_BRAM0) && (|w_strb_r);
    wire wr_b1 = wr_commit && !ip_busy && (aw_addr_r[11:10] == REGION_BRAM1) && (|w_strb_r);
    wire rd_b0 = ar_fire && (s_axi_araddr[11:10] == REGION_BRAM0);
    wire rd_b1 = ar_fire && (s_axi_araddr[11:10] == REGION_BRAM1);

    assign b0_en_a   = wr_b0 | rd_b0;
    assign b0_we_a   = wr_b0;
    assign b0_addr_a = wr_b0 ? aw_addr_r[BRAM_ADDR_WIDTH+1:2] : s_axi_araddr[BRAM_ADDR_WIDTH+1:2];
    assign b0_din_a  = w_data_r;

    assign b1_en_a   = wr_b1 | rd_b1;
    assign b1_we_a   = wr_b1;
    assign b1_addr_a = wr_b1 ? aw_addr_r[BRAM_ADDR_WIDTH+1:2] : s_axi_araddr[BRAM_ADDR_WIDTH+1:2];
    assign b1_din_a  = w_data_r;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            rd_state     <= RD_IDLE;
            ar_addr_r    <= 12'd0;
            s_axi_rdata  <= 32'd0;
            s_axi_rvalid <= 1'b0;
        end else begin
            case (rd_state)
                RD_IDLE: begin
                    if (ar_fire) begin
                        ar_addr_r <= s_axi_araddr[11:0];
                        if (s_axi_araddr[11:10] == REGION_BRAM0 || s_axi_araddr[11:10] == REGION_BRAM1) begin
                            rd_state <= RD_WAIT;
                        end else if (s_axi_araddr[11:10] == REGION_CSR) begin
                            s_axi_rdata  <= csr_rdata;
                            s_axi_rvalid <= 1'b1;
                            rd_state     <= RD_RESP;
                        end else begin
                            s_axi_rdata  <= 32'd0;
                            s_axi_rvalid <= 1'b1;
                            rd_state     <= RD_RESP;
                        end
                    end
                end

                RD_WAIT: begin
                    if (ar_addr_r[11:10] == REGION_BRAM0) begin
                        s_axi_rdata <= b0_dout_a;
                    end else begin
                        s_axi_rdata <= b1_dout_a;
                    end
                    s_axi_rvalid <= 1'b1;
                    rd_state     <= RD_RESP;
                end

                RD_RESP: begin
                    if (s_axi_rvalid && s_axi_rready) begin
                        s_axi_rvalid <= 1'b0;
                        rd_state     <= RD_IDLE;
                    end
                end

                default: begin
                    rd_state     <= RD_IDLE;
                    s_axi_rvalid <= 1'b0;
                end
            endcase
        end
    end

    wire                       b0_en_b;
    wire                       b0_we_b;
    wire [BRAM_ADDR_WIDTH-1:0] b0_addr_b;
    wire [31:0]                b0_din_b;
    wire [31:0]                b0_dout_b;

    wire                       b1_en_b;
    wire                       b1_we_b;
    wire [BRAM_ADDR_WIDTH-1:0] b1_addr_b;
    wire [31:0]                b1_din_b;
    wire [31:0]                b1_dout_b;

    bram_tdp #(
        .DATA_WIDTH (32),
        .ADDR_WIDTH (BRAM_ADDR_WIDTH),
        .DEPTH      (DEPTH)
    ) u_bram0 (
        .clk    (s_axi_aclk),
        .en_a   (b0_en_a),
        .we_a   (b0_we_a),
        .addr_a (b0_addr_a),
        .din_a  (b0_din_a),
        .dout_a (b0_dout_a),
        .en_b   (b0_en_b),
        .we_b   (b0_we_b),
        .addr_b (b0_addr_b),
        .din_b  (b0_din_b),
        .dout_b (b0_dout_b)
    );

    bram_tdp #(
        .DATA_WIDTH (32),
        .ADDR_WIDTH (BRAM_ADDR_WIDTH),
        .DEPTH      (DEPTH)
    ) u_bram1 (
        .clk    (s_axi_aclk),
        .en_a   (b1_en_a),
        .we_a   (b1_we_a),
        .addr_a (b1_addr_a),
        .din_a  (b1_din_a),
        .dout_a (b1_dout_a),
        .en_b   (b1_en_b),
        .we_b   (b1_we_b),
        .addr_b (b1_addr_b),
        .din_b  (b1_din_b),
        .dout_b (b1_dout_b)
    );

    dmacopy_engine #(
        .DATA_WIDTH (32),
        .ADDR_WIDTH (BRAM_ADDR_WIDTH),
        .DEPTH      (DEPTH)
    ) u_engine (
        .clk             (s_axi_aclk),
        .rst_n           (s_axi_aresetn),
        .start_pulse     (start_pulse),
        .soft_rst        (soft_rst_pulse),
        .cfg_mode        (reg_mode),
        .cfg_dir         (reg_dir),
        .cfg_src_addr    (reg_src_addr),
        .cfg_dst_addr    (reg_dst_addr),
        .cfg_length      (reg_length),
        .busy            (eng_busy),
        .done_pulse      (eng_done_pulse),
        .err_range_pulse (eng_err_range_pulse),
        .match_flag      (eng_match_flag),
        .mismatch_cnt    (eng_mismatch_cnt),
        .first_err_idx   (eng_first_err_idx),
        .cycle_cnt       (eng_cycle_cnt),
        .b0_en           (b0_en_b),
        .b0_we           (b0_we_b),
        .b0_addr         (b0_addr_b),
        .b0_din          (b0_din_b),
        .b0_dout         (b0_dout_b),
        .b1_en           (b1_en_b),
        .b1_we           (b1_we_b),
        .b1_addr         (b1_addr_b),
        .b1_din          (b1_din_b),
        .b1_dout         (b1_dout_b)
    );

endmodule
