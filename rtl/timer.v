// timer.v -- 16-bit hardware timer peripheral for DSD-8
//
// The data bus is only 8 bits wide, so firmware reads the 16-bit count as
// two bytes. Port map (inside io_bus, Section 7.2 "timer" slot):
//
//   Port 0x30  read   LOW byte of the count. This read also snapshots the
//                     HIGH byte into a shadow register, so the pair
//                     (0x30 then 0x32) is always coherent even though the
//                     counter keeps running between the two IN instructions.
//   Port 0x31  write  control:  bit 0 = enable   (1 = count, 0 = pause)
//                               bit 1 = clear    (1 = count <- 0x0000)
//                               bit 2 = clr_ovf  (1 = clear sticky overflow flag)
//                               bits 7:3 reserved
//   Port 0x31  read   status:   bit 0 = enable
//                               bit 1 = overflow flag (sticky; set when the
//                                       count wraps 0xFFFF -> 0x0000)
//   Port 0x32  read   HIGH byte snapshot taken by the last read of 0x30.
//
// Behaviour notes (all covered by tb/tb_timer.v):
//   - The counter adds 1 on every clock while enabled.
//   - A control write takes priority over counting on that clock: the
//     counter neither increments nor wraps in the cycle of the write.
//   - `overflow` is a one-clock pulse in the cycle AFTER the wrap
//     (registered), and `ovf_flag` is the sticky version firmware can poll.
//   - This timer is 16 bits wide. Port 0x30 still returns just the low
//     byte (as the earlier 8-bit version of this file did), so older
//     8-bit-only code keeps working.

`ifndef TIMER_V
`define TIMER_V

module timer (
    input  wire        clk,
    input  wire        rst_n,

    // Bus interface (compatible with io_bus)
    input  wire [7:0]  port,       // 0x30 = low, 0x31 = ctrl/status, 0x32 = high
    input  wire [7:0]  wdata,
    output reg  [7:0]  rdata,
    input  wire        rd,
    input  wire        wr,
    output wire        ready,

    // Direct hardware status outputs
    output wire [15:0] count,
    output wire        enabled,
    output reg         overflow,   // one-clock pulse after 0xFFFF -> 0x0000
    output wire        ovf_flag    // sticky overflow flag (status bit 1)
);

    reg [15:0] timer_count;
    reg        timer_enable;
    reg        ovf_sticky;
    reg [7:0]  hi_shadow;

    assign ready    = 1'b1;        // always answers in one cycle, never stalls
    assign count    = timer_count;
    assign enabled  = timer_enable;
    assign ovf_flag = ovf_sticky;

    wire ctrl_wr = wr && (port == 8'h31);

    always @(posedge clk) begin
        if (!rst_n) begin
            timer_count  <= 16'h0000;
            timer_enable <= 1'b0;
            ovf_sticky   <= 1'b0;
            hi_shadow    <= 8'h00;
            overflow     <= 1'b0;
        end else begin
            overflow <= 1'b0;

            // Reading the low byte snapshots the high byte.
            if (rd && port == 8'h30) begin
                hi_shadow <= timer_count[15:8];
            end

            if (ctrl_wr) begin
                timer_enable <= wdata[0];
                if (wdata[1]) timer_count <= 16'h0000;
                if (wdata[2]) ovf_sticky  <= 1'b0;
            end else if (timer_enable) begin
                timer_count <= timer_count + 16'h0001;
                if (timer_count == 16'hFFFF) begin
                    overflow   <= 1'b1;
                    ovf_sticky <= 1'b1;
                end
            end
        end
    end

    // Combinational bus read
    always @(*) begin
        rdata = 8'h00;
        if (rd) begin
            case (port)
                8'h30:   rdata = timer_count[7:0];
                8'h31:   rdata = {6'b000000, ovf_sticky, timer_enable};
                8'h32:   rdata = hi_shadow;
                default: rdata = 8'h00;
            endcase
        end
    end

    // Only bit 2:0 of the control write are defined.
    // verilator lint_off UNUSEDSIGNAL
    wire [4:0] unused_wdata = wdata[7:3];
    // verilator lint_on UNUSEDSIGNAL

endmodule

`endif
