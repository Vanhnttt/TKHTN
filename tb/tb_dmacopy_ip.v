`timescale 1ns / 1ps
module tb_dmacopy_ip;

    localparam CLK_PERIOD = 10;
    localparam BRAM_DEPTH = 256;

    localparam [11:0] ADDR_CTRL          = 12'h000;
    localparam [11:0] ADDR_STATUS        = 12'h004;
    localparam [11:0] ADDR_SRC_ADDR      = 12'h008;
    localparam [11:0] ADDR_DST_ADDR      = 12'h00C;
    localparam [11:0] ADDR_LENGTH        = 12'h010;
    localparam [11:0] ADDR_MISMATCH_CNT  = 12'h014;
    localparam [11:0] ADDR_FIRST_ERR_IDX = 12'h018;
    localparam [11:0] ADDR_CYCLE_CNT     = 12'h01C;
    localparam [11:0] ADDR_IP_ID         = 12'h020;
    localparam [11:0] ADDR_BRAM0_BASE    = 12'h400;
    localparam [11:0] ADDR_BRAM1_BASE    = 12'h800;

    localparam [31:0] CTRL_START         = 32'h0000_0001;
    localparam [31:0] CTRL_MODE_COPY     = 32'h0000_0000;
    localparam [31:0] CTRL_MODE_COMPARE  = 32'h0000_0002;
    localparam [31:0] CTRL_MODE_COPY_VER = 32'h0000_0004;
    localparam [31:0] CTRL_DIR_0_TO_1    = 32'h0000_0000;
    localparam [31:0] CTRL_DIR_1_TO_0    = 32'h0000_0008;
    localparam [31:0] CTRL_SOFT_RST      = 32'h0000_0010;
    localparam [31:0] CTRL_IRQ_EN        = 32'h0000_0020;

    reg         aclk;
    reg         aresetn;
    reg  [11:0] awaddr;
    reg  [2:0]  awprot;
    reg         awvalid;
    wire        awready;
    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         wvalid;
    wire        wready;
    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready;
    reg  [11:0] araddr;
    reg  [2:0]  arprot;
    reg         arvalid;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready;
    wire        irq;

    integer err_total;
    integer i;
    reg [31:0] rd_val;
    reg [31:0] st_val;
    reg [31:0] cyc_val;
    reg [31:0] mm_cnt;
    reg [31:0] first_idx;

    dmacopy_ip #(
        .C_S_AXI_DATA_WIDTH (32),
        .C_S_AXI_ADDR_WIDTH (12),
        .BRAM_ADDR_WIDTH    (8)
    ) dut (
        .s_axi_aclk    (aclk),
        .s_axi_aresetn (aresetn),
        .s_axi_awaddr  (awaddr),
        .s_axi_awprot  (awprot),
        .s_axi_awvalid (awvalid),
        .s_axi_awready (awready),
        .s_axi_wdata   (wdata),
        .s_axi_wstrb   (wstrb),
        .s_axi_wvalid  (wvalid),
        .s_axi_wready  (wready),
        .s_axi_bresp   (bresp),
        .s_axi_bvalid  (bvalid),
        .s_axi_bready  (bready),
        .s_axi_araddr  (araddr),
        .s_axi_arprot  (arprot),
        .s_axi_arvalid (arvalid),
        .s_axi_arready (arready),
        .s_axi_rdata   (rdata),
        .s_axi_rresp   (rresp),
        .s_axi_rvalid  (rvalid),
        .s_axi_rready  (rready),
        .irq           (irq)
    );

    initial aclk = 1'b0;
    always #(CLK_PERIOD/2) aclk = ~aclk;

    task axi_write;
        input [11:0] addr;
        input [31:0] data;
        reg aw_done;
        reg w_done;
        begin
            @(posedge aclk);
            awaddr  <= addr;
            awprot  <= 3'b000;
            awvalid <= 1'b1;
            wdata   <= data;
            wstrb   <= 4'hF;
            wvalid  <= 1'b1;
            bready  <= 1'b1;
            aw_done = 1'b0;
            w_done  = 1'b0;

            while (!aw_done || !w_done) begin
                @(posedge aclk);
                if (awvalid && awready) begin
                    awvalid <= 1'b0;
                    aw_done = 1'b1;
                end
                if (wvalid && wready) begin
                    wvalid <= 1'b0;
                    w_done = 1'b1;
                end
            end

            while (!bvalid) @(posedge aclk);
            @(posedge aclk);
            bready <= 1'b0;
        end
    endtask

    task axi_read;
        input  [11:0] addr;
        output [31:0] data_out;
        begin
            @(posedge aclk);
            araddr  <= addr;
            arprot  <= 3'b000;
            arvalid <= 1'b1;
            rready  <= 1'b1;

            @(posedge aclk);
            while (!arready) @(posedge aclk);
            arvalid <= 1'b0;

            while (!rvalid) @(posedge aclk);
            data_out = rdata;
            @(posedge aclk);
            rready <= 1'b0;
        end
    endtask

    task wait_done;
        output [31:0] status_out;
        begin
            status_out = 32'd0;
            while (status_out[1] == 1'b0) begin
                axi_read(ADDR_STATUS, status_out);
            end
        end
    endtask

    task check_eq;
        input [255:0] label;
        input [31:0]  got;
        input [31:0]  exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s: got 0x%08X (%0d), expected 0x%08X (%0d)", label, got, got, exp, exp);
                err_total = err_total + 1;
            end
        end
    endtask

    initial begin
        err_total = 0;
        aresetn   = 1'b0;
        awaddr    = 12'd0;
        awprot    = 3'd0;
        awvalid   = 1'b0;
        wdata     = 32'd0;
        wstrb     = 4'd0;
        wvalid    = 1'b0;
        bready    = 1'b0;
        araddr    = 12'd0;
        arprot    = 3'd0;
        arvalid   = 1'b0;
        rready    = 1'b0;

        repeat (5) @(posedge aclk);
        aresetn = 1'b1;
        repeat (2) @(posedge aclk);

        $display("========================================================");
        $display("   STARTING dmacopy_ip AXI4-Lite SELF-CHECKING TEST     ");
        $display("========================================================");

        axi_read(ADDR_IP_ID, rd_val);
        check_eq("TEST1 IP_ID", rd_val, 32'hDC01_0100);
        $display("[INFO] TEST 1: IP_ID = 0x%08X", rd_val);

        for (i = 0; i < 16; i = i + 1) begin
            axi_write(ADDR_BRAM0_BASE + ((4 + i) << 2), 32'hA500_0000 + i);
            axi_write(ADDR_BRAM1_BASE + ((10 + i) << 2), 32'h0000_0000);
        end

        axi_write(ADDR_SRC_ADDR, 32'd4);
        axi_write(ADDR_DST_ADDR, 32'd10);
        axi_write(ADDR_LENGTH,   32'd16);
        axi_write(ADDR_CTRL,     CTRL_START | CTRL_MODE_COPY | CTRL_DIR_0_TO_1 | CTRL_IRQ_EN);

        wait_done(st_val);
        check_eq("TEST2 IRQ high", {31'd0, irq}, 32'd1);
        check_eq("TEST2 ERR_RANGE=0", {31'd0, st_val[3]}, 32'd0);

        axi_read(ADDR_CYCLE_CNT, cyc_val);
        check_eq("TEST2 CYCLE_CNT (16+1)", cyc_val, 32'd17);

        for (i = 0; i < 16; i = i + 1) begin
            axi_read(ADDR_BRAM1_BASE + ((10 + i) << 2), rd_val);
            check_eq("TEST2 BRAM1 word", rd_val, 32'hA500_0000 + i);
        end

        axi_write(ADDR_STATUS, 32'h0000_0002);
        @(posedge aclk);
        check_eq("TEST2 IRQ cleared", {31'd0, irq}, 32'd0);
        $display("[INFO] TEST 2: COPY 16 words PASS (cycles=%0d)", cyc_val);

        axi_write(ADDR_CTRL, CTRL_START | CTRL_MODE_COMPARE | CTRL_DIR_0_TO_1);
        wait_done(st_val);
        check_eq("TEST3 MATCH=1", {31'd0, st_val[2]}, 32'd1);
        axi_read(ADDR_MISMATCH_CNT, mm_cnt);
        check_eq("TEST3 MISMATCH_CNT=0", mm_cnt, 32'd0);
        $display("[INFO] TEST 3: COMPARE (exact match) PASS");

        axi_write(ADDR_BRAM1_BASE + ((10 + 3)  << 2), 32'hDEAD_BEEF);
        axi_write(ADDR_BRAM1_BASE + ((10 + 11) << 2), 32'hBAD0_CAFE);

        axi_write(ADDR_CTRL, CTRL_START | CTRL_MODE_COMPARE | CTRL_DIR_0_TO_1);
        wait_done(st_val);
        check_eq("TEST4 MATCH=0", {31'd0, st_val[2]}, 32'd0);
        axi_read(ADDR_MISMATCH_CNT, mm_cnt);
        axi_read(ADDR_FIRST_ERR_IDX, first_idx);
        check_eq("TEST4 MISMATCH_CNT=2", mm_cnt, 32'd2);
        check_eq("TEST4 FIRST_ERR_IDX=3", first_idx, 32'd3);
        $display("[INFO] TEST 4: COMPARE (2 mismatches, first_idx=%0d) PASS", first_idx);

        axi_write(ADDR_SRC_ADDR, 32'd10);
        axi_write(ADDR_DST_ADDR, 32'd30);
        axi_write(ADDR_LENGTH,   32'd16);
        axi_write(ADDR_CTRL,     CTRL_START | CTRL_MODE_COPY_VER | CTRL_DIR_1_TO_0);

        wait_done(st_val);
        check_eq("TEST5 MATCH=1", {31'd0, st_val[2]}, 32'd1);
        axi_read(ADDR_CYCLE_CNT, cyc_val);
        check_eq("TEST5 CYCLE_CNT (17+17)", cyc_val, 32'd34);

        axi_read(ADDR_BRAM0_BASE + ((30 + 3) << 2), rd_val);
        check_eq("TEST5 BRAM0[33]", rd_val, 32'hDEAD_BEEF);
        $display("[INFO] TEST 5: COPY+VERIFY reverse PASS (cycles=%0d)", cyc_val);

        axi_write(ADDR_BRAM0_BASE + (255 << 2), 32'h1234_5678);
        axi_write(ADDR_BRAM1_BASE + (0   << 2), 32'h0000_0000);
        axi_write(ADDR_SRC_ADDR, 32'd255);
        axi_write(ADDR_DST_ADDR, 32'd0);
        axi_write(ADDR_LENGTH,   32'd1);
        axi_write(ADDR_CTRL,     CTRL_START | CTRL_MODE_COPY_VER | CTRL_DIR_0_TO_1);

        wait_done(st_val);
        check_eq("TEST6 MATCH=1", {31'd0, st_val[2]}, 32'd1);
        axi_read(ADDR_BRAM1_BASE + (0 << 2), rd_val);
        check_eq("TEST6 BRAM1[0]", rd_val, 32'h1234_5678);
        $display("[INFO] TEST 6: Edge case LENGTH=1 PASS");

        for (i = 0; i < BRAM_DEPTH; i = i + 1) begin
            axi_write(ADDR_BRAM0_BASE + (i << 2), (i << 16) ^ 32'h5A5A_0000 ^ i);
        end
        axi_write(ADDR_SRC_ADDR, 32'd0);
        axi_write(ADDR_DST_ADDR, 32'd0);
        axi_write(ADDR_LENGTH,   32'd256);
        axi_write(ADDR_CTRL,     CTRL_START | CTRL_MODE_COPY_VER | CTRL_DIR_0_TO_1);

        wait_done(st_val);
        check_eq("TEST7 FULL MATCH=1", {31'd0, st_val[2]}, 32'd1);
        axi_read(ADDR_CYCLE_CNT, cyc_val);
        check_eq("TEST7 CYCLE_CNT (257+257)", cyc_val, 32'd514);
        $display("[INFO] TEST 7: Full 256-word COPY+VERIFY PASS (cycles=%0d)", cyc_val);

        axi_write(ADDR_SRC_ADDR, 32'd0);
        axi_write(ADDR_DST_ADDR, 32'd0);
        axi_write(ADDR_LENGTH,   32'd0);
        axi_write(ADDR_CTRL,     CTRL_START | CTRL_MODE_COPY);
        wait_done(st_val);
        check_eq("TEST8A ERR_RANGE (LEN=0)", {31'd0, st_val[3]}, 32'd1);

        axi_write(ADDR_SRC_ADDR, 32'd250);
        axi_write(ADDR_DST_ADDR, 32'd0);
        axi_write(ADDR_LENGTH,   32'd10);
        axi_write(ADDR_CTRL,     CTRL_START | CTRL_MODE_COPY);
        wait_done(st_val);
        check_eq("TEST8B ERR_RANGE (OOB)", {31'd0, st_val[3]}, 32'd1);

        axi_write(ADDR_CTRL, CTRL_SOFT_RST);
        axi_read(ADDR_STATUS, st_val);
        check_eq("TEST8C SOFT_RST STATUS=0", st_val, 32'd0);
        $display("[INFO] TEST 8: Range Error & SOFT_RST PASS");

        $display("========================================================");
        if (err_total == 0) begin
            $display("   ALL TESTS PASSED SUCCESSFULLY (0 ERRORS)!");
        end else begin
            $display("   TEST FAILED WITH %0d ERRORS!", err_total);
        end
        $display("========================================================");
        $finish;
    end

endmodule
