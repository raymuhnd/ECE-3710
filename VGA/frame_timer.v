// Count the start of each active-low VGA vertical sync pulse in the CPU domain.
module frame_timer (
    input  wire        clk,        // 50 MHz CPU clock
    input  wire        rst_n,
    input  wire        vga_vs,     // From vga_controller
    input  wire        frame_clr,
    output reg  [15:0] frame_cnt,
    output reg         frame_tick  // High for one CPU cycle per counted frame
);

    reg vs_meta, vs_sync, vs_prev;
    wire vs_fall = vs_prev && !vs_sync;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Require an observed high before counting a falling edge.
            vs_meta    <= 1'b0;
            vs_sync    <= 1'b0;
            vs_prev    <= 1'b0;
            frame_cnt  <= 16'd0;
            frame_tick <= 1'b0;
        end else begin
            vs_meta <= vga_vs;
            vs_sync <= vs_meta;
            vs_prev <= vs_sync;

            frame_tick <= vs_fall;

            if (frame_clr)
                frame_cnt <= 16'd0;
            else if (vs_fall)
                frame_cnt <= frame_cnt + 16'd1;
        end
    end
endmodule
