// =============================================================================
// ASIC Design — Lab 1: Unified Self-Checking Testbench
// Exercises all 10 RTL modules in lab1_rtl.sv sequentially.
// =============================================================================
`timescale 1ns/1ps

module tb_lab1;
    // -------------------------------------------------------------------------
    // Clocks
    // -------------------------------------------------------------------------
    logic clk  = 1'b0; // 100 MHz shared clock for Section 1 DUTs
    logic wclk = 1'b0; // 100 MHz write clock for async_fifo
    logic rclk = 1'b0; // ~58.8 MHz non-harmonic read clock for async_fifo

    always #5.0 clk  = ~clk;
    always #5.0 wclk = ~wclk;
    always #8.5 rclk = ~rclk;

    // -------------------------------------------------------------------------
    // 1.1 Sequence Detector Signals & Instances
    // -------------------------------------------------------------------------
    logic rst_n_seq = 1'b0;
    logic seq_din = 1'b0, mealy_det, moore_det;
    logic p_din1 = 1'b0, p_det1, p_din2 = 1'b0, p_det2;

    overlapping_seq_detector u_mealy (
        .clk(clk), .rst_n(rst_n_seq), .din(seq_din), .detect(mealy_det)
    );

    overlapping_seq_detector_moore u_moore (
        .clk(clk), .rst_n(rst_n_seq), .din(seq_din), .detect(moore_det)
    );

    param_seq_detector #(.SEQ_LEN(5), .TARGET(5'b10010)) u_param1 (
        .clk(clk), .rst_n(rst_n_seq), .din(p_din1), .detect(p_det1)
    );

    param_seq_detector #(.SEQ_LEN(5), .TARGET(5'b00101)) u_param2 (
        .clk(clk), .rst_n(rst_n_seq), .din(p_din2), .detect(p_det2)
    );

    // -------------------------------------------------------------------------
    // 1.2 MAC Unit Signals & Instances
    // -------------------------------------------------------------------------
    logic        rst_n_mac = 1'b0;
    logic [7:0]  mac_a = 8'd0, mac_b = 8'd0;
    logic [11:0] mac_acc, mac_pipe_acc;

    mac_unit u_mac (
        .clk(clk), .rst_n(rst_n_mac), .a(mac_a), .b(mac_b), .acc(mac_acc)
    );

    mac_unit_pipelined u_mac_pipe (
        .clk(clk), .rst_n(rst_n_mac), .a(mac_a), .b(mac_b), .acc(mac_pipe_acc)
    );

    // -------------------------------------------------------------------------
    // 1.3 Synchronous FIFO Signals & Instances
    // -------------------------------------------------------------------------
    localparam int SFIFO_D = 4;
    localparam int FIFO_W  = 16;

    logic              rst_n_sfifo = 1'b0;
    logic              sf_in_valid = 1'b0, sf_in_ready, sf_out_valid, sf_out_ready = 1'b0;
    logic [FIFO_W-1:0] sf_w_data = '0, sf_r_data;
    logic [FIFO_W-1:0] sf_q[$];

    sync_fifo #(.FIFO_DEPTH(SFIFO_D), .DATA_W(FIFO_W)) u_sfifo (
        .clk(clk), .rst_n(rst_n_sfifo),
        .in_valid(sf_in_valid), .in_ready(sf_in_ready), .w_data(sf_w_data),
        .out_valid(sf_out_valid), .out_ready(sf_out_ready), .r_data(sf_r_data)
    );

    logic              rst_n_bfifo = 1'b0;
    logic              bf_in_valid = 1'b0, bf_in_ready, bf_out_valid, bf_out_ready = 1'b0;
    logic [FIFO_W-1:0] bf_w_data = '0, bf_r_data;
    logic [FIFO_W-1:0] bf_q[$];

    sync_fifo_bypass #(.FIFO_DEPTH(SFIFO_D), .DATA_W(FIFO_W)) u_bfifo (
        .clk(clk), .rst_n(rst_n_bfifo),
        .in_valid(bf_in_valid), .in_ready(bf_in_ready), .w_data(bf_w_data),
        .out_valid(bf_out_valid), .out_ready(bf_out_ready), .r_data(bf_r_data)
    );

    // -------------------------------------------------------------------------
    // 1.4 Arbiter Signals & Instances
    // -------------------------------------------------------------------------
    localparam int ARB_N = 8;
    logic             rst_n_rr = 1'b0;
    logic [ARB_N-1:0] fp_reqs = '0, fp_grants;
    logic             fp_valid;
    logic [ARB_N-1:0] rr_reqs = '0, rr_grants;
    logic             rr_valid;

    fixed_prio_arbiter #(.REQUESTERS(ARB_N)) u_fp_arb (
        .reqs(fp_reqs), .grants(fp_grants), .grants_valid(fp_valid)
    );

    rr_arbiter #(.REQUESTERS(ARB_N)) u_rr_arb (
        .clk(clk), .rst_n(rst_n_rr), .reqs(rr_reqs), .grants(rr_grants), .grants_valid(rr_valid)
    );

    // -------------------------------------------------------------------------
    // 2.4 Asynchronous FIFO Signals & Instance
    // -------------------------------------------------------------------------
    localparam int AFIFO_D = 8;
    logic              rst_n_afifo = 1'b0;
    logic              af_in_valid = 1'b0, af_in_ready, af_out_valid, af_out_ready = 1'b0;
    logic [FIFO_W-1:0] af_w_data = '0, af_r_data;
    logic [FIFO_W-1:0] af_q[$];

    async_fifo #(.FIFO_DEPTH(AFIFO_D), .DATA_W(FIFO_W)) u_afifo (
        .rclk(rclk), .wclk(wclk), .rst_n(rst_n_afifo),
        .in_valid(af_in_valid), .in_ready(af_in_ready), .w_data(af_w_data),
        .out_valid(af_out_valid), .out_ready(af_out_ready), .r_data(af_r_data)
    );

    // -------------------------------------------------------------------------
    // Active Scoreboards (gated by each FIFO's reset)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst_n_sfifo) begin
            if (sf_in_valid && sf_in_ready)
                sf_q.push_back(sf_w_data);
            if (sf_out_valid && sf_out_ready) begin
                logic [FIFO_W-1:0] exp;
                if (sf_q.size() == 0)
                    $fatal(1, "FAIL [1.3.a sync_fifo]: Read while queue empty");
                exp = sf_q.pop_front();
                if (sf_r_data !== exp)
                    $fatal(1, "FAIL [1.3.a sync_fifo]: got=0x%04h exp=0x%04h", sf_r_data, exp);
            end
        end

        if (rst_n_bfifo) begin
            // Push first so same-cycle empty bypass finds w_data immediately
            if (bf_in_valid && bf_in_ready)
                bf_q.push_back(bf_w_data);
            if (bf_out_valid && bf_out_ready) begin
                logic [FIFO_W-1:0] exp;
                if (bf_q.size() == 0)
                    $fatal(1, "FAIL [1.3.b sync_fifo_bypass]: Read while queue empty");
                exp = bf_q.pop_front();
                if (bf_r_data !== exp)
                    $fatal(1, "FAIL [1.3.b sync_fifo_bypass]: got=0x%04h exp=0x%04h", bf_r_data, exp);
            end
        end
    end

    always @(posedge wclk) begin
        if (rst_n_afifo && af_in_valid && af_in_ready)
            af_q.push_back(af_w_data);
    end

    always @(posedge rclk) begin
        if (rst_n_afifo && af_out_valid && af_out_ready) begin
            logic [FIFO_W-1:0] exp;
            if (af_q.size() == 0)
                $fatal(1, "FAIL [2.4 async_fifo]: Read while queue empty");
            exp = af_q.pop_front();
            if (af_r_data !== exp)
                $fatal(1, "FAIL [2.4 async_fifo]: got=0x%04h exp=0x%04h", af_r_data, exp);
        end
    end

    // -------------------------------------------------------------------------
    // Individual Test Tasks
    // -------------------------------------------------------------------------
    task automatic test_seq_detectors();
        localparam int N = 14;
        // Overlapping stream: '10010' followed immediately by '010' -> matches at idx 4, 7, 12
        logic [0:N-1] stream = 14'b10010010100100;
        logic [0:N-1] exp    = 14'b00001001000010;
        // Leading-zero reset guard stream for '00101'
        logic [0:7]   s_lz   = 8'b10100101;
        logic [0:7]   e_lz   = 8'b00000001;

        rst_n_seq = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst_n_seq = 1'b1;

        for (int i = 0; i < N; i++) begin
            seq_din = stream[i];
            p_din1  = stream[i];
            p_din2  = (i < 8) ? s_lz[i] : 1'b0;
            #1; // Check Mealy & param outputs same cycle
            if (mealy_det !== exp[i])
                $fatal(1, "FAIL [1.1.a Mealy idx=%0d]: got=%b exp=%b", i, mealy_det, exp[i]);
            if (p_det1 !== exp[i])
                $fatal(1, "FAIL [1.1.c param1 idx=%0d]: got=%b exp=%b", i, p_det1, exp[i]);
            if (i < 8 && p_det2 !== e_lz[i])
                $fatal(1, "FAIL [1.1.c param2 leading-zero idx=%0d]: got=%b exp=%b", i, p_det2, e_lz[i]);
            @(posedge clk);
            #1; // Check Moore output after clock edge
            if (moore_det !== exp[i])
                $fatal(1, "FAIL [1.1.b Moore idx=%0d]: got=%b exp=%b", i, moore_det, exp[i]);
            @(negedge clk);
        end
        rst_n_seq = 1'b0;
        $display("PASS [1.1] overlapping_seq_detector (Mealy, Moore, Parameterizable)");
    endtask

    task automatic test_mac_units();
        logic [11:0] exp_acc, exp_pipe_acc, pipe_prod;
        exp_acc      = 12'd0;
        exp_pipe_acc = 12'd0;
        pipe_prod    = 12'd0;

        rst_n_mac = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst_n_mac = 1'b1;

        for (int i = 0; i < 25; i++) begin
            logic [11:0] cur_prod;
            mac_a    = 8'((i * 37 + 13) & 8'hFF);
            mac_b    = 8'((i * 53 + 7)  & 8'hFF);
            cur_prod = {4'd0, mac_a} * {4'd0, mac_b};
            @(posedge clk);
            exp_acc      = exp_acc + cur_prod;
            exp_pipe_acc = exp_pipe_acc + pipe_prod;
            pipe_prod    = cur_prod;
            #1;
            if (mac_acc !== exp_acc)
                $fatal(1, "FAIL [1.2.a mac_unit cyc=%0d]: got=%0d exp=%0d", i, mac_acc, exp_acc);
            if (mac_pipe_acc !== exp_pipe_acc)
                $fatal(1, "FAIL [1.2.b mac_unit_pipelined cyc=%0d]: got=%0d exp=%0d", i, mac_pipe_acc, exp_pipe_acc);
            @(negedge clk);
        end

        // Asynchronous active-low reset check between clock edges
        #2 rst_n_mac = 1'b0;
        #1;
        if (mac_acc !== 12'd0 || mac_pipe_acc !== 12'd0)
            $fatal(1, "FAIL [1.2 MAC]: async rst_n did not clear outputs immediately");
        $display("PASS [1.2] mac_unit & mac_unit_pipelined");
    endtask

    task automatic test_sync_fifo();
        rst_n_sfifo = 1'b0;
        sf_in_valid = 1'b0; sf_out_ready = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst_n_sfifo = 1'b1;

        // Fill completely
        for (int i = 0; i < SFIFO_D; i++) begin
            @(negedge clk);
            sf_in_valid = 1'b1; sf_out_ready = 1'b0;
            sf_w_data   = 16'hA000 + 16'(i);
        end
        @(posedge clk); #1;
        if (sf_in_ready) $fatal(1, "FAIL [1.3.a]: Expected full (in_ready == 0)");

        // Randomized push/pop stress test
        for (int i = 0; i < 60; i++) begin
            @(negedge clk);
            sf_in_valid  = ($urandom_range(0, 1) == 1);
            sf_out_ready = ($urandom_range(0, 1) == 1);
            sf_w_data    = 16'($urandom);
        end

        // Drain completely
        @(negedge clk);
        sf_in_valid = 1'b0; sf_out_ready = 1'b1;
        repeat (SFIFO_D + 2) @(posedge clk); #1;
        if (sf_out_valid || sf_q.size() != 0)
            $fatal(1, "FAIL [1.3.a]: Expected empty after drain");
        rst_n_sfifo = 1'b0;
        $display("PASS [1.3.a] sync_fifo");
    endtask

    task automatic test_sync_fifo_bypass();
        rst_n_bfifo = 1'b0;
        bf_in_valid = 1'b0; bf_out_ready = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst_n_bfifo = 1'b1;

        // 1. Empty same-cycle bypass
        bf_in_valid = 1'b1; bf_out_ready = 1'b1; bf_w_data = 16'hCAFE;
        #1;
        if (!bf_out_valid || !bf_in_ready || bf_r_data !== 16'hCAFE)
            $fatal(1, "FAIL [1.3.b]: Empty bypass failed");
        @(posedge clk);

        // 2. Fill completely, then do full simultaneous push/pop
        for (int i = 0; i < SFIFO_D; i++) begin
            @(negedge clk);
            bf_in_valid = 1'b1; bf_out_ready = 1'b0; bf_w_data = 16'h1000 + 16'(i);
        end
        @(posedge clk);

        @(negedge clk);
        bf_in_valid = 1'b1; bf_out_ready = 1'b1; bf_w_data = 16'h2000;
        #1;
        if (!bf_in_ready || !bf_out_valid)
            $fatal(1, "FAIL [1.3.b]: Full simultaneous push/pop failed");
        repeat (6) begin
            @(posedge clk); @(negedge clk);
            bf_w_data = bf_w_data + 16'd1;
        end

        // 3. Randomized stress & drain
        for (int i = 0; i < 60; i++) begin
            @(negedge clk);
            bf_in_valid  = ($urandom_range(0, 1) == 1);
            bf_out_ready = ($urandom_range(0, 1) == 1);
            bf_w_data    = 16'($urandom);
        end
        @(negedge clk);
        bf_in_valid = 1'b0; bf_out_ready = 1'b1;
        repeat (SFIFO_D + 2) @(posedge clk); #1;
        if (bf_out_valid || bf_q.size() != 0)
            $fatal(1, "FAIL [1.3.b]: Expected empty after drain");
        rst_n_bfifo = 1'b0;
        $display("PASS [1.3.b] sync_fifo_bypass");
    endtask

    task automatic check_rr(input logic [ARB_N-1:0] r, input logic [ARB_N-1:0] exp_g, input logic exp_v);
        rr_reqs = r;
        #1;
        if (rr_grants !== exp_g || rr_valid !== exp_v)
            $fatal(1, "FAIL [1.4.b rr_arbiter]: reqs=%b got=%b/%b exp=%b/%b",
                   r, rr_grants, rr_valid, exp_g, exp_v);
        if ((rr_grants & (rr_grants - ARB_N'(1))) != '0)
            $fatal(1, "FAIL [1.4.b rr_arbiter]: grants not one-hot0 (%b)", rr_grants);
        @(posedge clk);
        @(negedge clk);
    endtask

    task automatic test_arbiters();
        // 1.4.a Exhaustive 256-vector check for fixed_prio_arbiter
        for (int v = 0; v < (1 << ARB_N); v++) begin
            logic [ARB_N-1:0] exp_g;
            logic             exp_v;
            fp_reqs = ARB_N'(v);
            #1;
            exp_g = '0; exp_v = 1'b0;
            for (int b = 0; b < ARB_N; b++) begin
                if (fp_reqs[b]) begin
                    exp_g[b] = 1'b1; exp_v = 1'b1; break;
                end
            end
            if (fp_grants !== exp_g || fp_valid !== exp_v)
                $fatal(1, "FAIL [1.4.a fixed_prio_arbiter]: reqs=%b got=%b/%b exp=%b/%b",
                       fp_reqs, fp_grants, fp_valid, exp_g, exp_v);
        end
        $display("PASS [1.4.a] fixed_prio_arbiter (256/256 vectors)");

        // 1.4.b Round-robin priority rotation, idle hold, and MSB wrap-around
        rst_n_rr = 1'b0; rr_reqs = '0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst_n_rr = 1'b1;

        check_rr(8'b0000_0000, 8'b0000_0000, 1'b0);
        check_rr(8'b0101_0010, 8'b0000_0010, 1'b1); // bit 1
        check_rr(8'b0101_0010, 8'b0001_0000, 1'b1); // bit 4
        check_rr(8'b0101_0010, 8'b0100_0000, 1'b1); // bit 6
        check_rr(8'b0101_0010, 8'b0000_0010, 1'b1); // wrap -> bit 1
        check_rr(8'b0000_0000, 8'b0000_0000, 1'b0); // idle preserves mask
        check_rr(8'b0101_0010, 8'b0001_0000, 1'b1); // bit 4
        check_rr(8'b1000_0001, 8'b1000_0000, 1'b1); // bit 7 -> mask becomes 0
        check_rr(8'b1000_0001, 8'b0000_0001, 1'b1); // wrap -> bit 0
        rst_n_rr = 1'b0;
        $display("PASS [1.4.b] rr_arbiter");
    endtask

    task automatic test_async_fifo();
        localparam int TOTAL = 300;
        rst_n_afifo = 1'b0;
        af_in_valid = 1'b0; af_out_ready = 1'b0;
        #35;
        rst_n_afifo = 1'b1;

        fork
            // Writer thread (wclk domain, strict valid/ready stability)
            begin
                int sent = 0;
                logic holding = 1'b0;
                while (sent < TOTAL) begin
                    @(negedge wclk);
                    if (!holding) begin
                        af_in_valid = (sent < 50) ? 1'b1 : ($urandom_range(0, 3) != 0);
                        af_w_data   = 16'(sent);
                        holding     = af_in_valid;
                    end
                    @(posedge wclk);
                    if (af_in_valid && af_in_ready) begin
                        sent++;
                        holding = 1'b0;
                    end
                end
                @(negedge wclk) af_in_valid = 1'b0;
            end

            // Reader thread (rclk domain)
            begin
                int recvd = 0;
                repeat (15) @(posedge rclk); // Force full backpressure initially
                while (recvd < TOTAL) begin
                    @(negedge rclk);
                    af_out_ready = (recvd > 250) ? 1'b1 : ($urandom_range(0, 2) != 0);
                    @(posedge rclk);
                    if (af_out_valid && af_out_ready)
                        recvd++;
                end
                @(negedge rclk) af_out_ready = 1'b0;
            end
        join

        repeat (6) @(posedge rclk);
        if (af_q.size() != 0 || af_out_valid)
            $fatal(1, "FAIL [2.4 async_fifo]: Items left over (q_size=%0d)", af_q.size());
        rst_n_afifo = 1'b0;
        $display("PASS [2.4] async_fifo (%0d cross-domain transfers)", TOTAL);
    endtask

    // -------------------------------------------------------------------------
    // Main Runner
    // -------------------------------------------------------------------------
    initial begin
        $dumpfile("tb_lab1.vcd");
        $dumpvars(0, tb_lab1);

        test_seq_detectors();
        test_mac_units();
        test_sync_fifo();
        test_sync_fifo_bypass();
        test_arbiters();
        test_async_fifo();

        $display("=========================================");
        $display("ALL LAB 1 TESTS PASSED (10/10 MODULES)");
        $display("=========================================");
        $finish;
    end
endmodule
