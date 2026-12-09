// tb_io_bus.v -- self-checking unit testbench for io_bus port decode
// Covers: switches/buttons reads, LED/7-seg writes, routing of the 16-bit
// timer (0x30-0x32) inside the bus, forwarding of other ports to the
// peripheral side, and that timer ports are NOT forwarded.
`timescale 1ns/1ps

module tb_io_bus;
    reg        clk, rst_n;
    reg  [7:0] io_port, io_wdata;
    wire [7:0] io_rdata;
    reg        io_rd, io_wr;
    wire       io_ready;
    reg  [7:0] switches;
    reg  [4:0] buttons;
    wire [7:0] leds, seg_value, seg_enable;
    wire [7:0] periph_port, periph_wdata;
    reg  [7:0] periph_rdata;
    wire       periph_rd, periph_wr;
    reg        periph_ready;
    wire       wd_expired, wd_reset_req;
    integer errors;

    io_bus dut (
        .clk(clk), .rst_n(rst_n),
        .io_port(io_port), .io_wdata(io_wdata), .io_rdata(io_rdata),
        .io_rd(io_rd), .io_wr(io_wr), .io_ready(io_ready),
        .switches(switches), .buttons(buttons), .leds(leds),
        .seg_value(seg_value), .seg_enable(seg_enable),
        .periph_port(periph_port), .periph_wdata(periph_wdata),
        .periph_rdata(periph_rdata), .periph_rd(periph_rd),
        .periph_wr(periph_wr), .periph_ready(periph_ready),
        .wd_expired(wd_expired), .wd_reset_req(wd_reset_req)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    task expect8(input [7:0] got, input [7:0] exp, input [255:0] what);
        begin
            if (got !== exp) begin
                $display("ERROR: %0s expected %h, got %h", what, exp, got);
                errors = errors + 1;
            end
        end
    endtask

    task write(input [7:0] p, input [7:0] v);
        begin
            io_port = p; io_wdata = v; io_wr = 1; io_rd = 0;
            @(negedge clk);
            io_wr = 0;
        end
    endtask

    task read(input [7:0] p, output [7:0] d);
        begin
            io_port = p; io_rd = 1; io_wr = 0;
            #1 d = io_rdata;
            @(negedge clk);
            io_rd = 0;
        end
    endtask

    reg [7:0] d;

    initial begin
        errors = 0;
        io_port = 0; io_wdata = 0; io_rd = 0; io_wr = 0;
        switches = 8'hA5; buttons = 5'h15;
        periph_rdata = 8'hEE; periph_ready = 1'b1;
        rst_n = 0; @(negedge clk); @(negedge clk); rst_n = 1; @(negedge clk);

        read(8'h00, d); expect8(d, 8'hA5, "switches");
        read(8'h01, d); expect8(d, 8'h15, "buttons");

        write(8'h02, 8'h5B); expect8(leds, 8'h5B, "leds");
        write(8'h10, 8'h3F); expect8(seg_value, 8'h3F, "seg_value");
        write(8'h11, 8'h0A); expect8(seg_enable, 8'h0A, "seg_enable");

        // ordinary peripheral port is forwarded
        io_port = 8'h21; io_rd = 1; #1;
        expect8(periph_port, 8'h21, "periph_port forwarded");
        if (periph_rd !== 1'b1) begin $display("ERROR: periph_rd not asserted for 0x21"); errors = errors + 1; end
        expect8(io_rdata, 8'h00, "0x21 read comes from bus decode");
        io_port = 8'h40; #1;
        expect8(io_rdata, 8'hEE, "0x40 read from periph");
        io_rd = 0;

        // timer ports are handled inside the bus and not forwarded
        io_port = 8'h31; io_wdata = 8'h03; io_wr = 1; #1;
        if (periph_wr !== 1'b0) begin $display("ERROR: timer write leaked to periph"); errors = errors + 1; end
        if (io_ready !== 1'b1) begin $display("ERROR: timer not ready"); errors = errors + 1; end
        @(negedge clk); io_wr = 0;
        repeat (300) @(negedge clk);
        read(8'h30, d);           // low byte, snapshots high
        read(8'h32, d);
        expect8(d, 8'h01, "timer high byte via bus");
        read(8'h31, d); expect8(d, 8'h01, "timer status via bus (enabled, no overflow)");

        if (errors == 0) $display("TESTBENCH: PASS");
        else             $display("TESTBENCH: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
