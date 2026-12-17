// Controls: SW9 up = run, SW9 down = reset. SW1 up = debug start (no need to wait for the song).
// Lanes: D / KEY0 = LEFT, F / KEY1 = DOWN, J / KEY2 = UP, K / KEY3 = RIGHT.
module ddr_top (
    input  wire       clk,          // CLOCK_50
    input  wire       run_sw,       // SW[9]: 1 = run, 0 = hold in reset
    input  wire       dbg_sw,       // SW[0]: 0 = HEX5-2 show frame counter, 1 = show CPU PC
    input  wire       start_sw,     // SW[1]: 1 = debug start (game begins right after D/F/J/K)
    input  wire [1:0] level_sw,
    input  wire [3:0] key_n,        // KEY[3:0], active low
    input  wire       ps2_clk,
    input  wire       ps2_dat,

    output wire       vga_clk,
    output wire       vga_blank_n,
    output wire       vga_sync_n,
    output wire       vga_vs,
    output wire       vga_hs,
    output wire [7:0] r,
    output wire [7:0] g,
    output wire [7:0] b,

    output wire       aud_xck,
    output wire       aud_bclk,
    output wire       aud_daclrck,
    output wire       aud_adclrck,
    output wire       aud_dacdat,
    input  wire       aud_adcdat,
    output wire       i2c_sclk,
    inout  wire       i2c_sdat,

    output wire [9:0] ledr,
    output wire [6:0] hex0, hex1, hex2, hex3, hex4, hex5
);

    // Reset synchronizer: SW9 going down resets everything immediately
    reg [2:0] rst_sync;
    always @(posedge clk or negedge run_sw) begin
        if (!run_sw) rst_sync <= 3'b000;
        else         rst_sync <= {rst_sync[1:0], 1'b1};
    end
    wire rst_n = rst_sync[2];

    // VGA
    wire [9:0]  hcount, vcount;
    wire        hs_raw, vs_raw, blank_raw;
    wire [10:0] tile_raddr;
    wire [15:0] tile_rdata;
    wire        tile_we;
    wire [10:0] tile_waddr;
    wire [15:0] tile_wdata;

    assign vga_sync_n = 1'b0;

    clk_divider clk_div (.clk(clk), .rst(rst_n), .div_clk(vga_clk));

    vga_controller vga_ctrl (
        .vga_clk(vga_clk), .rst(rst_n),
        .vga_hs(hs_raw), .vga_vs(vs_raw), .vga_blank_n(blank_raw),
        .hcount(hcount), .vcount(vcount)
    );

    glyph_bitgen bitgen (
        .vga_clk(vga_clk), .hcount(hcount), .vcount(vcount),
        .blank_n_in(blank_raw), .hs_in(hs_raw), .vs_in(vs_raw),
        .tile_addr(tile_raddr), .tile_data(tile_rdata),
        .rgb({r, g, b}),
        .blank_n_out(vga_blank_n), .hs_out(vga_hs), .vs_out(vga_vs)
    );

    tile_ram tiles (
        .wclk(clk), .we(tile_we), .waddr(tile_waddr), .wdata(tile_wdata),
        .rclk(vga_clk), .raddr(tile_raddr), .rdata(tile_rdata)
    );

    // CPU
    wire [15:0] mem_addr, mem_wdata, mem_rdata;
    wire        music_started;

    // SW1 for the debug start 
    reg [1:0] sw1_sync;
    always @(posedge clk) sw1_sync <= {sw1_sync[0], start_sw};
    wire sw1_up = sw1_sync[1];
    reg [1:0] lvl_s0, lvl_s1;
    always @(posedge clk) begin lvl_s0 <= level_sw; lvl_s1 <= lvl_s0; end
    wire        mem_en, mem_we;
    wire [15:0] cpu_pc;

    cpu u_cpu (
        .clk(clk), .rst_n(rst_n),
        .mem_addr(mem_addr), .mem_wdata(mem_wdata),
        .mem_en(mem_en), .mem_we(mem_we), .mem_rdata(mem_rdata),
        .pc_out(cpu_pc), .ir_out(), .state_out()
    );

    // stores to 0x8000-0x87FF go to the tile map (write-only from the CPU)
    assign tile_we    = mem_en & mem_we & (mem_addr[15:11] == 5'b10000);
    assign tile_waddr = mem_addr[10:0];
    assign tile_wdata = mem_wdata;

    // timers + keyboard
    wire [15:0] frame_cnt;
    wire        frame_clr;
    wire [3:0]  kb_state, kb_sticky, kb_lost, kb_clr;
    wire [15:0] kb_ts0, kb_ts1, kb_ts2, kb_ts3;
    wire [7:0]  kb_lastcode;
    wire        kb_rx_err;

    frame_timer u_frame (
        .clk(clk), .rst_n(rst_n), .vga_vs(vs_raw), .frame_clr(frame_clr),
        .frame_cnt(frame_cnt), .frame_tick()
    );

    kb_interface u_kb (
        .clk(clk), .rst_n(rst_n), .ps2_clk(ps2_clk), .ps2_dat(ps2_dat),
        .key_n(key_n), .time_now(frame_cnt), .clear(kb_clr),
        .state(kb_state), .sticky(kb_sticky), .lost(kb_lost),
        .ts0(kb_ts0), .ts1(kb_ts1), .ts2(kb_ts2), .ts3(kb_ts3),
        .lastcode(kb_lastcode), .rx_err(kb_rx_err)
    );

    // bus decode + RAM
    wire [15:0] ram_q;
    wire [14:0] bram_addr;
    wire [15:0] bram_wdata;
    wire        bram_we;

    mmio_bus u_bus (
        .clk(clk), .rst_n(rst_n),
        .addr(mem_addr), .wdata(mem_wdata), .we(mem_en & mem_we),
        .bram_q(ram_q),
        .frame_cnt(frame_cnt), .overrun(1'b0),
        .kb_state(kb_state), .kb_sticky(kb_sticky), .kb_lost(kb_lost),
        .kb_ts0(kb_ts0), .kb_ts1(kb_ts1), .kb_ts2(kb_ts2), .kb_ts3(kb_ts3),
        .kb_lastcode(kb_lastcode),
        .audio_started(music_started),
        .sw1_up(sw1_up), .level_sw(lvl_s1),
        .rdata(mem_rdata),
        .bram_addr(bram_addr), .bram_wdata(bram_wdata), .bram_we(bram_we),
        .kb_clr(kb_clr), .commit(), .spr_we(), .frame_clr(frame_clr),
        .spr_waddr(), .spr_wdata(), .score(), .debug()
    );

    ram #(.ADDR_WIDTH(13), .INIT_FILE("ddr_game.hex")) u_ram (
        .clk(clk), .en(mem_en & ~mem_addr[15]), .we(bram_we),
        .addr(bram_addr[12:0]), .data(bram_wdata), .q(ram_q)
    );

    //audio
    wire audio_we = mem_en & mem_we & (mem_addr == 16'hF00A);

    audio_out #(.SFX_LEN(4096), .SFX_FILE("sfx.hex")) u_audio (
        .clk(clk), .rst_n(rst_n),
        .ctrl_we(audio_we), .ctrl_data(mem_wdata[2:0]), .music_started(music_started),
        .aud_xck(aud_xck), .aud_bclk(aud_bclk), .aud_daclrck(aud_daclrck), .aud_adclrck(aud_adclrck),
        .aud_dacdat(aud_dacdat), .aud_adcdat(aud_adcdat),
        .i2c_sclk(i2c_sclk), .i2c_sdat(i2c_sdat)
    );

    // board debug
    assign ledr = {rst_n, 5'b0, kb_state};

    seg7 h0 (.v(kb_lastcode[3:0]), .seg(hex0));
    seg7 h1 (.v(kb_lastcode[7:4]), .seg(hex1));
    wire [15:0] hex_val = dbg_sw ? cpu_pc : frame_cnt;
    seg7 h2 (.v(hex_val[3:0]),   .seg(hex2));
    seg7 h3 (.v(hex_val[7:4]),   .seg(hex3));
    seg7 h4 (.v(hex_val[11:8]),  .seg(hex4));
    seg7 h5 (.v(hex_val[15:12]), .seg(hex5));

endmodule

module seg7 (
    input  wire [3:0] v,
    output reg  [6:0] seg
);
    always @(*) begin
        case (v)
            4'h0: seg = 7'b1000000;  4'h1: seg = 7'b1111001;
            4'h2: seg = 7'b0100100;  4'h3: seg = 7'b0110000;
            4'h4: seg = 7'b0011001;  4'h5: seg = 7'b0010010;
            4'h6: seg = 7'b0000010;  4'h7: seg = 7'b1111000;
            4'h8: seg = 7'b0000000;  4'h9: seg = 7'b0010000;
            4'hA: seg = 7'b0001000;  4'hB: seg = 7'b0000011;
            4'hC: seg = 7'b1000110;  4'hD: seg = 7'b0100001;
            4'hE: seg = 7'b0000110;  default: seg = 7'b0001110;
        endcase
    end
endmodule
