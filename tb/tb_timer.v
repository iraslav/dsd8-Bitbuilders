// tb_timer.v -- self-checking unit testbench for the 16-bit hardware timer
//
// Expected values are written out from the spec in this file (plain
// numbers / a behavioural model of the counter), not copied from timer.v.
`timescale 1ns/1ps

module tb_timer;

    reg         clk;
    reg         rst_n;
    reg  [7:0]  port;
    reg  [7:0]  wdata;
    wire [7:0]  rdata;
    reg         rd;
    reg         wr;
    wire        ready;
    wire [15:0] count;
    wire        enabled;
    wire        overflow;
    wire        ovf_flag;

    integer errors;
    integer i;
    reg [7:0] lo, hi;
    reg [15:0] model;       // independent reference counter for the long run
    integer ovf_pulses;

    timer dut (
        .clk(clk), .rst_n(rst_n), .port(port), .wdata(wdata), .rdata(rdata),
        .rd(rd), .wr(wr), .ready(ready), .count(count), .enabled(enabled),
        .overflow(overflow), .ovf_flag(ovf_flag)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task check16(input [15:0] got, input [15:0] exp, input [255:0] what);
        begin
            if (got !== exp) begin
                $display("ERROR: %0s expected %h, got %h", what, exp, got);
                errors = errors + 1;
            end
        end
    endtask

    task check1(input got, input exp, input [255:0] what);
        begin
            if (got !== exp) begin
                $display("ERROR: %0s expected %b, got %b", what, exp, got);
                errors = errors + 1;
            end
        end
    endtask

    // One-clock control write (port 0x31)
    task ctrl(input [7:0] v);
        begin
            port = 8'h31; wdata = v; wr = 1'b1;
            @(negedge clk);
            wr = 1'b0;
        end
    endtask

    // Combinational bus read; returns data sampled before the next edge,
    // then lets one clock pass (the read may latch the shadow register).
    task busread(input [7:0] p, output [7:0] d);
        begin
            port = p; rd = 1'b1;
            #1 d = rdata;
            @(negedge clk);
            rd = 1'b0;
        end
    endtask

    initial begin
        errors = 0; ovf_pulses = 0;
        port = 8'h00; wdata = 8'h00; rd = 1'b0; wr = 1'b0;

        // ---- reset state ----
        rst_n = 1'b0;
        @(negedge clk); @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        check16(count, 16'h0000, "reset count");
        check1(enabled, 1'b0, "reset enable");
        check1(ovf_flag, 1'b0, "reset ovf_flag");
        check1(ready, 1'b1, "ready");

        // ---- idle: does not count while disabled ----
        repeat (5) @(negedge clk);
        check16(count, 16'h0000, "disabled holds 0");

        // ---- enable, count 5 clocks ----
        ctrl(8'h01);
        repeat (5) @(negedge clk);
        check16(count, 16'h0005, "after 5 clocks");
        busread(8'h30, lo);
        if (lo !== 8'h05) begin $display("ERROR: port 0x30 read %h, want 05", lo); errors = errors + 1; end

        // ---- pause holds ----
        ctrl(8'h00);
        repeat (3) @(negedge clk);
        check16(count, 16'h0006, "paused holds");   // 5 clocks + 1 during the read; the pause write cycle does not count
        // status: enable=0
        busread(8'h31, lo);
        if (lo !== 8'h00) begin $display("ERROR: status %h, want 00", lo); errors = errors + 1; end

        // ---- clear ----
        ctrl(8'h02);
        check16(count, 16'h0000, "clear");
        busread(8'h31, lo);
        if (lo !== 8'h00) begin $display("ERROR: status after clear %h, want 00", lo); errors = errors + 1; end

        // ---- control write cycle neither increments nor wraps ----
        ctrl(8'h01);                       // enable (no increment this clock)
        check16(count, 16'h0000, "ctrl write cycle does not count");
        ctrl(8'h01);                       // another write while running: still no tick
        check16(count, 16'h0000, "ctrl write while running does not count");
        repeat (4) @(negedge clk);
        check16(count, 16'h0004, "counting resumes");

        // ---- 16-bit coherence: high byte comes from the LOW-read snapshot ----
        ctrl(8'h03);                       // enable + clear, restart at 0
        repeat (300) @(negedge clk);       // 0x012C
        busread(8'h30, lo);                // snapshot taken here
        repeat (50) @(negedge clk);        // counter moves on...
        busread(8'h32, hi);                // ...but 0x32 still reflects the snapshot
        if (hi !== 8'h01) begin $display("ERROR: high byte %h, want 01", hi); errors = errors + 1; end
        if (lo !== 8'h2C) begin
            $display("ERROR: low byte %h, want 2C", lo); errors = errors + 1;
        end

        // ---- writes to read-only ports 0x30 / 0x32 are ignored ----
        ctrl(8'h00);
        ctrl(8'h02);                       // count = 0
        port = 8'h30; wdata = 8'hFF; wr = 1'b1; @(negedge clk);
        port = 8'h32; wdata = 8'hFF; @(negedge clk);
        wr = 1'b0;
        check16(count, 16'h0000, "writes to 0x30/0x32 ignored");

        // ---- full 16-bit wrap against an independent model ----
        ctrl(8'h03);                       // enable + clear; this clock only applies the write
        model = 16'h0000;
        ovf_pulses = 0;
        for (i = 0; i < 65600; i = i + 1) begin
            @(negedge clk);
            model = model + 16'h0001;
            if (overflow) ovf_pulses = ovf_pulses + 1;
            if (count !== model) begin
                if (errors < 20) $display("ERROR: cycle %0d count %h, model %h", i, count, model);
                errors = errors + 1;
            end
        end
        if (ovf_pulses !== 1) begin
            $display("ERROR: expected exactly 1 overflow pulse, saw %0d", ovf_pulses);
            errors = errors + 1;
        end
        check1(ovf_flag, 1'b1, "sticky ovf_flag set after wrap");
        busread(8'h31, lo);
        if (lo !== 8'h03) begin $display("ERROR: status after wrap %h, want 03", lo); errors = errors + 1; end

        // ---- clear sticky flag with bit 2, timer keeps running ----
        ctrl(8'h05);
        check1(ovf_flag, 1'b0, "ovf_flag cleared by ctrl bit 2");
        check1(enabled, 1'b1, "still enabled after clr_ovf");

        // ---- reset clears everything again ----
        rst_n = 1'b0; @(negedge clk); @(negedge clk); rst_n = 1'b1; @(negedge clk);
        check16(count, 16'h0000, "count after reset");
        check1(enabled, 1'b0, "enable after reset");
        check1(ovf_flag, 1'b0, "ovf_flag after reset");

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end

endmodule
