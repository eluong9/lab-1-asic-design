// =============================================================================
// ASIC Design — Lab 1: RTL & CDC
// Consolidated RTL file containing all Section 1 & Section 2 modules:
//   1.1.a  overlapping_seq_detector        (Mealy '10010')
//   1.1.b  overlapping_seq_detector_moore  (Moore '10010')
//   1.1.c  param_seq_detector              (Bonus parameterizable shift-reg)
//   1.2.a  mac_unit                        (Single-cycle 8x8 -> 12-bit MAC)
//   1.2.b  mac_unit_pipelined              (2-stage pipelined MAC)
//   1.3.a  sync_fifo                       (Standard FWFT synchronous FIFO)
//   1.3.b  sync_fifo_bypass                (Zero-latency bypass sync FIFO)
//   1.4.a  fixed_prio_arbiter              (Fixed-priority arbiter, 0 highest)
//   1.4.b  rr_arbiter                      (Round-robin priority-mask arbiter)
//   2.4    async_fifo                      (Async FIFO w/ Gray ptrs & 2-FF sync)
// =============================================================================

// -----------------------------------------------------------------------------
// 1.1.a: Overlapping Sequence Detector (Mealy) for '10010'
// -----------------------------------------------------------------------------
module overlapping_seq_detector (
    input  logic clk,
    input  logic rst_n,
    input  logic din,   // input bit
    output logic detect // pulses high when 10010 is seen
);
    typedef enum logic [2:0] {
        S0, // ""
        S1, // "1"
        S2, // "10"
        S3, // "100"
        S4  // "1001"
    } state_t;

    state_t state, next_state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S0;
        else        state <= next_state;
    end

    always_comb begin
        next_state = S0;
        detect     = 1'b0;
        case (state)
            S0: next_state = din ? S1 : S0;
            S1: next_state = din ? S1 : S2;
            S2: next_state = din ? S1 : S3;
            S3: next_state = din ? S4 : S0;
            S4: begin
                if (din) begin
                    next_state = S1;
                end else begin
                    next_state = S2; // Overlap: trailing "10"
                    detect     = 1'b1;
                end
            end
            default: next_state = S0;
        endcase
    end
endmodule

// -----------------------------------------------------------------------------
// 1.1.b: Overlapping Sequence Detector (Moore) for '10010'
// -----------------------------------------------------------------------------
module overlapping_seq_detector_moore (
    input  logic clk,
    input  logic rst_n,
    input  logic din,   // input bit
    output logic detect // high in match state (1 cycle after final bit)
);
    typedef enum logic [2:0] {
        S0, // ""
        S1, // "1"
        S2, // "10"
        S3, // "100"
        S4, // "1001"
        S5  // "10010" (match)
    } state_t;

    state_t state, next_state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S0;
        else        state <= next_state;
    end

    always_comb begin
        next_state = S0;
        case (state)
            S0: next_state = din ? S1 : S0;
            S1: next_state = din ? S1 : S2;
            S2: next_state = din ? S1 : S3;
            S3: next_state = din ? S4 : S0;
            S4: next_state = din ? S1 : S5;
            S5: next_state = din ? S1 : S3; // Overlap from trailing "10"
            default: next_state = S0;
        endcase
    end

    assign detect = (state == S5);
endmodule

// -----------------------------------------------------------------------------
// 1.1.c (Bonus): Parameterizable Overlapping Sequence Detector (Shift Register)
// -----------------------------------------------------------------------------
module param_seq_detector #(
    parameter int                 SEQ_LEN = 5,
    parameter logic [SEQ_LEN-1:0] TARGET  = 5'b10010
) (
    input  logic clk,
    input  logic rst_n,
    input  logic din,
    output logic detect
);
    generate
        if (SEQ_LEN < 1) begin : gen_len_err
            $fatal(1, "SEQ_LEN (%0d) must be >= 1", SEQ_LEN);
        end
    endgenerate

    localparam int CNT_W = $clog2(SEQ_LEN + 1);

    logic [SEQ_LEN-1:0] shift_reg, next_window;
    logic [CNT_W-1:0]   valid_cnt;

    generate
        if (SEQ_LEN == 1) begin : gen_len1
            assign next_window = din;
        end else begin : gen_len_n
            assign next_window = {shift_reg[SEQ_LEN-2:0], din};
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shift_reg <= '0;
            valid_cnt <= '0;
        end else begin
            shift_reg <= next_window;
            if (valid_cnt < CNT_W'(SEQ_LEN))
                valid_cnt <= valid_cnt + CNT_W'(1);
        end
    end

    // Mealy-style match; valid_cnt prevents false positives on reset zeros
    assign detect = (valid_cnt >= CNT_W'(SEQ_LEN - 1)) && (next_window == TARGET);
endmodule

// -----------------------------------------------------------------------------
// 1.2.a: Single-Cycle Multiply-and-Accumulate (MAC) Unit
// -----------------------------------------------------------------------------
module mac_unit (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [7:0]  a,
    input  logic [7:0]  b,
    output logic [11:0] acc
);
    // Lower 12 bits of the 8x8 unsigned product (exact modulo 2^12)
    logic [11:0] prod;
    assign prod = {4'd0, a} * {4'd0, b};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) acc <= 12'd0;
        else        acc <= acc + prod;
    end
endmodule

// -----------------------------------------------------------------------------
// 1.2.b: Two-Stage Pipelined Multiply-and-Accumulate (MAC) Unit
// -----------------------------------------------------------------------------
module mac_unit_pipelined (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [7:0]  a,
    input  logic [7:0]  b,
    output logic [11:0] acc
);
    logic [11:0] prod_comb;
    logic [11:0] prod_q;

    assign prod_comb = {4'd0, a} * {4'd0, b};

    // Stage 1: Multiply
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) prod_q <= 12'd0;
        else        prod_q <= prod_comb;
    end

    // Stage 2: Accumulate
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) acc <= 12'd0;
        else        acc <= acc + prod_q;
    end
endmodule

// -----------------------------------------------------------------------------
// 1.3.a: Standard Synchronous FIFO (First-Word Fall-Through)
// Note: out_valid is an output and out_ready is an input, matching Lecture 1
// Slide 32 and Lab 2.4 (correcting the swapped directions in 1.3.a skeleton).
// -----------------------------------------------------------------------------
module sync_fifo #(
    parameter int FIFO_DEPTH = 32,
    parameter int DATA_W     = 16
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              in_valid,
    output logic              in_ready,
    input  logic [DATA_W-1:0] w_data,
    output logic              out_valid,
    input  logic              out_ready,
    output logic [DATA_W-1:0] r_data
);
    generate
        if (FIFO_DEPTH < 2 || (FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0) begin : gen_depth_err
            $fatal(1, "FIFO_DEPTH (%0d) must be a power of 2 >= 2", FIFO_DEPTH);
        end
    endgenerate

    localparam int ADDR_W = $clog2(FIFO_DEPTH);

    logic [DATA_W-1:0] mem [0:FIFO_DEPTH-1];
    logic [ADDR_W:0]   w_ptr, r_ptr;
    logic              full, empty;
    logic              do_write, do_read;

    assign empty = (w_ptr == r_ptr);
    assign full  = (w_ptr[ADDR_W] != r_ptr[ADDR_W]) &&
                   (w_ptr[ADDR_W-1:0] == r_ptr[ADDR_W-1:0]);

    assign in_ready  = !full;
    assign out_valid = !empty;

    assign do_write  = in_valid && in_ready;
    assign do_read   = out_valid && out_ready;

    // First-word fall-through combinational read
    assign r_data    = mem[r_ptr[ADDR_W-1:0]];

    always_ff @(posedge clk) begin
        if (do_write)
            mem[w_ptr[ADDR_W-1:0]] <= w_data;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_ptr <= '0;
            r_ptr <= '0;
        end else begin
            if (do_write) w_ptr <= w_ptr + (ADDR_W + 1)'(1);
            if (do_read)  r_ptr <= r_ptr + (ADDR_W + 1)'(1);
        end
    end
endmodule

// -----------------------------------------------------------------------------
// 1.3.b: Zero-Latency Synchronous FIFO (Empty Bypass & Full Push/Pop)
// -----------------------------------------------------------------------------
module sync_fifo_bypass #(
    parameter int FIFO_DEPTH = 32,
    parameter int DATA_W     = 16
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              in_valid,
    output logic              in_ready,
    input  logic [DATA_W-1:0] w_data,
    output logic              out_valid,
    input  logic              out_ready,
    output logic [DATA_W-1:0] r_data
);
    generate
        if (FIFO_DEPTH < 2 || (FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0) begin : gen_depth_err
            $fatal(1, "FIFO_DEPTH (%0d) must be a power of 2 >= 2", FIFO_DEPTH);
        end
    endgenerate

    localparam int ADDR_W = $clog2(FIFO_DEPTH);

    logic [DATA_W-1:0] mem [0:FIFO_DEPTH-1];
    logic [ADDR_W:0]   w_ptr, r_ptr;
    logic              full, empty, bypass;
    logic              do_write, do_read;

    assign empty  = (w_ptr == r_ptr);
    assign full   = (w_ptr[ADDR_W] != r_ptr[ADDR_W]) &&
                    (w_ptr[ADDR_W-1:0] == r_ptr[ADDR_W-1:0]);
    assign bypass = empty && in_valid && out_ready;

    assign in_ready  = !full  || out_ready;
    assign out_valid = !empty || in_valid;
    assign r_data    = empty ? w_data : mem[r_ptr[ADDR_W-1:0]];

    assign do_write  = in_valid && in_ready && !bypass;
    assign do_read   = out_valid && out_ready && !bypass;

    always_ff @(posedge clk) begin
        if (do_write)
            mem[w_ptr[ADDR_W-1:0]] <= w_data;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_ptr <= '0;
            r_ptr <= '0;
        end else begin
            if (do_write) w_ptr <= w_ptr + (ADDR_W + 1)'(1);
            if (do_read)  r_ptr <= r_ptr + (ADDR_W + 1)'(1);
        end
    end
endmodule

// -----------------------------------------------------------------------------
// 1.4.a: Fixed-Priority Arbiter (Requester 0 highest priority -> N-1 lowest)
// -----------------------------------------------------------------------------
module fixed_prio_arbiter #(
    parameter int REQUESTERS = 8
) (
    input  logic [REQUESTERS-1:0] reqs,
    output logic [REQUESTERS-1:0] grants,
    output logic                  grants_valid
);
    // Two's-complement bit trick isolates the lowest-index set bit
    assign grants       = reqs & (~reqs + REQUESTERS'(1));
    assign grants_valid = |reqs;
endmodule

// -----------------------------------------------------------------------------
// 1.4.b: Round-Robin Arbiter (Dual Fixed-Priority Arbiters + Priority Masking)
// -----------------------------------------------------------------------------
module rr_arbiter #(
    parameter int REQUESTERS = 8
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic [REQUESTERS-1:0] reqs,
    output logic [REQUESTERS-1:0] grants,
    output logic                  grants_valid
);
    logic [REQUESTERS-1:0] priority_mask;
    logic [REQUESTERS-1:0] masked_reqs;
    logic [REQUESTERS-1:0] masked_grants, unmasked_grants;
    logic                  masked_valid, unmasked_valid;

    assign masked_reqs = reqs & priority_mask;

    fixed_prio_arbiter #(
        .REQUESTERS(REQUESTERS)
    ) u_masked_arb (
        .reqs         (masked_reqs),
        .grants       (masked_grants),
        .grants_valid (masked_valid)
    );

    fixed_prio_arbiter #(
        .REQUESTERS(REQUESTERS)
    ) u_unmasked_arb (
        .reqs         (reqs),
        .grants       (unmasked_grants),
        .grants_valid (unmasked_valid)
    );

    assign grants       = masked_valid ? masked_grants : unmasked_grants;
    assign grants_valid = unmasked_valid;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            priority_mask <= '1; // Default priority starts at Requester 0
        end else if (grants_valid) begin
            // Clear bits 0..k; leave bits (k+1)..(N-1) set for next cycle
            priority_mask <= ~((grants - REQUESTERS'(1)) | grants);
        end
    end
endmodule

// -----------------------------------------------------------------------------
// 2.4: Asynchronous FIFO (Gray-Coded Pointers & 2-FF Synchronizers)
// -----------------------------------------------------------------------------
module async_fifo #(
    parameter int FIFO_DEPTH = 32,
    parameter int DATA_W     = 16
) (
    input  logic              rclk,
    input  logic              wclk,
    input  logic              rst_n,
    input  logic              in_valid,
    output logic              in_ready,
    input  logic [DATA_W-1:0] w_data,
    output logic              out_valid,
    input  logic              out_ready,
    output logic [DATA_W-1:0] r_data
);
    generate
        if (FIFO_DEPTH < 2 || (FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0) begin : gen_depth_err
            $fatal(1, "FIFO_DEPTH (%0d) must be a power of 2 >= 2", FIFO_DEPTH);
        end
    endgenerate

    localparam int              ADDR_W    = $clog2(FIFO_DEPTH);
    localparam logic [ADDR_W:0] FULL_MASK = ((ADDR_W + 1)'(2'b11)) << (ADDR_W - 1);

    logic [DATA_W-1:0] mem [0:FIFO_DEPTH-1];

    // Write-domain pointers
    logic [ADDR_W:0] w_ptr_bin,  w_ptr_bin_next;
    logic [ADDR_W:0] w_ptr_gray, w_ptr_gray_next;
    logic [ADDR_W:0] r_ptr_gray_sync1, r_ptr_gray_sync2;

    // Read-domain pointers
    logic [ADDR_W:0] r_ptr_bin,  r_ptr_bin_next;
    logic [ADDR_W:0] r_ptr_gray, r_ptr_gray_next;
    logic [ADDR_W:0] w_ptr_gray_sync1, w_ptr_gray_sync2;

    logic full, empty;
    logic do_write, do_read;

    // Write Clock Domain (wclk)
    assign full            = (w_ptr_gray == (r_ptr_gray_sync2 ^ FULL_MASK));
    assign in_ready        = !full;
    assign do_write        = in_valid && in_ready;

    assign w_ptr_bin_next  = w_ptr_bin + {{ADDR_W{1'b0}}, do_write};
    assign w_ptr_gray_next = w_ptr_bin_next ^ (w_ptr_bin_next >> 1);

    always_ff @(posedge wclk) begin
        if (do_write)
            mem[w_ptr_bin[ADDR_W-1:0]] <= w_data;
    end

    always_ff @(posedge wclk or negedge rst_n) begin
        if (!rst_n) begin
            w_ptr_bin        <= '0;
            w_ptr_gray       <= '0;
            r_ptr_gray_sync1 <= '0;
            r_ptr_gray_sync2 <= '0;
        end else begin
            w_ptr_bin        <= w_ptr_bin_next;
            w_ptr_gray       <= w_ptr_gray_next;
            r_ptr_gray_sync1 <= r_ptr_gray;
            r_ptr_gray_sync2 <= r_ptr_gray_sync1;
        end
    end

    // Read Clock Domain (rclk)
    assign empty           = (r_ptr_gray == w_ptr_gray_sync2);
    assign out_valid       = !empty;
    assign do_read         = out_valid && out_ready;

    assign r_ptr_bin_next  = r_ptr_bin + {{ADDR_W{1'b0}}, do_read};
    assign r_ptr_gray_next = r_ptr_bin_next ^ (r_ptr_bin_next >> 1);

    // Combinational FWFT read (safe once !empty because memory entry is stable)
    assign r_data          = mem[r_ptr_bin[ADDR_W-1:0]];

    always_ff @(posedge rclk or negedge rst_n) begin
        if (!rst_n) begin
            r_ptr_bin        <= '0;
            r_ptr_gray       <= '0;
            w_ptr_gray_sync1 <= '0;
            w_ptr_gray_sync2 <= '0;
        end else begin
            r_ptr_bin        <= r_ptr_bin_next;
            r_ptr_gray       <= r_ptr_gray_next;
            w_ptr_gray_sync1 <= w_ptr_gray;
            w_ptr_gray_sync2 <= w_ptr_gray_sync1;
        end
    end
endmodule
