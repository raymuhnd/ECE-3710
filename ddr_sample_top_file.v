// SAMPLE top level. Only the blocks that exist so far are wired for real.
// Anything marked TODO belongs to someone else (CPU, BRAM, ps2/kb_decoder, video).
module ddr_top (
    input  wire        CLOCK_50,
    input  wire [3:0]  KEY,        // fallback lanes (KEY0-3)
    input  wire [9:0]  SW,         // SW[9] = reset (assumption, change if D picks another)
    output wire        VGA_HS,
    output wire        VGA_VS,
    output wire        VGA_BLANK_N,
    output wire        VGA_CLK
);

    // ---------------- clocks and reset ----------------
    wire clk   = CLOCK_50;          // CPU / bus / frame_timer clock (50 MHz)
    wire rst_n = ~SW[9];

    // Placeholder 25 MHz pixel clock. Replace with B's PLL output.
    reg clk25;
    always @(posedge CLOCK_50) clk25 <= ~clk25;
    initial clk25 = 1'b0;
    assign VGA_CLK = clk25;

    // ---------------- VGA timing ----------------
    wire [9:0] hcount, vcount;
    wire       vga_hs, vga_vs, vga_blank_n;

    vga_controller u_vga (
        .vga_clk     (clk25),
        .rst         (rst_n),
        .vga_hs      (vga_hs),
        .vga_vs      (vga_vs),
        .vga_blank_n (vga_blank_n),
        .hcount      (hcount),
        .vcount      (vcount)
    );

    assign VGA_HS      = vga_hs;
    assign VGA_VS      = vga_vs;
    assign VGA_BLANK_N = vga_blank_n;

    // ---------------- frame timer ----------------
    wire [15:0] frame_cnt;
    wire        frame_tick;         // CPU domain only; B should NOT use this for COMMIT
    wire        frame_clr;          // from mmio_bus

    frame_timer u_frame_timer (
        .clk        (clk),
        .rst_n      (rst_n),
        .vga_vs     (vga_vs),
        .frame_clr  (frame_clr),
        .frame_cnt  (frame_cnt),
        .frame_tick (frame_tick)
    );

    // ---------------- keyboard registers ----------------
    wire [3:0]  kb_press = 4'b0000; // TODO: from kb_decoder / KEY fallback
    wire [3:0]  kb_rel   = 4'b0000; // TODO: from kb_decoder / KEY fallback
    wire [3:0]  kb_clr;             // from mmio_bus
    wire [3:0]  kb_state, kb_sticky, kb_lost;
    wire [15:0] kb_ts0, kb_ts1, kb_ts2, kb_ts3;
    wire [7:0]  kb_lastcode = 8'h00; // TODO: from ps2_rx

    kb_regs u_kb_regs (
        .clk      (clk),
        .rst_n    (rst_n),
        .press    (kb_press),
        .rel      (kb_rel),
        .clear    (kb_clr),
        .time_now (frame_cnt),      // Option A: time_now is the raw frame count
        .state    (kb_state),
        .sticky   (kb_sticky),
        .lost     (kb_lost),
        .ts0      (kb_ts0),
        .ts1      (kb_ts1),
        .ts2      (kb_ts2),
        .ts3      (kb_ts3)
    );

    // ---------------- CPU data port and bus ----------------
    wire [15:0] cpu_addr;           // TODO: from CRISC16 data port
    wire [15:0] cpu_wdata;          // TODO: from CRISC16 data port
    wire        cpu_we;             // TODO: from CRISC16 data port
    wire [15:0] cpu_rdata;          // TODO: to CRISC16 data port

    wire [15:0] bram_q;             // TODO: from BRAM port B
    wire [14:0] bram_addr;
    wire [15:0] bram_wdata;
    wire        bram_we;

    wire        commit, spr_we;
    wire [7:0]  spr_waddr;
    wire [15:0] spr_wdata;
    wire [15:0] score, debug;

    mmio_bus u_mmio_bus (
        .clk         (clk),
        .rst_n       (rst_n),
        .addr        (cpu_addr),
        .wdata       (cpu_wdata),
        .we          (cpu_we),
        .bram_q      (bram_q),
        .frame_cnt   (frame_cnt),
        .overrun     (1'b0),        // tied off for MVP
        .kb_state    (kb_state),
        .kb_sticky   (kb_sticky),
        .kb_lost     (kb_lost),
        .kb_ts0      (kb_ts0),
        .kb_ts1      (kb_ts1),
        .kb_ts2      (kb_ts2),
        .kb_ts3      (kb_ts3),
        .kb_lastcode (kb_lastcode),
        .rdata       (cpu_rdata),
        .bram_addr   (bram_addr),
        .bram_wdata  (bram_wdata),
        .bram_we     (bram_we),
        .kb_clr      (kb_clr),
        .commit      (commit),
        .frame_clr   (frame_clr),   // new output you add to mmio_bus
        .spr_we      (spr_we),
        .spr_waddr   (spr_waddr),
        .spr_wdata   (spr_wdata),
        .score       (score),
        .debug       (debug)
    );

    // TODO (D): CRISC16 CPU, BRAM (port A fetch, port B data), ps2_rx, kb_decoder,
    // sprite/tile video using commit, spr_* and vcount/hcount in the 25 MHz domain.

endmodule
