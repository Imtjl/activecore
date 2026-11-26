`timescale 1ns/1ps
module tb_sqrt_pipeline;
    bit clk, rst, valid_i;
    logic [31:0] x, y;
    logic valid_o;
    always #5 clk = !clk;
    sqrt_pipeline dut(clk, rst, valid_i, x, valid_o, y);

    int cycle, checked;
    localparam int MAX_CYCLES = 2048;
    logic [31:0] arg_at [0:MAX_CYCLES-1];
    bit [MAX_CYCLES-1:0] expected_valid;

    task automatic tick(input bit reset, input bit send, input logic [31:0] arg);
        longint unsigned root, next_root;
        @(negedge clk);
        rst = reset;
        valid_i = send;
        x = arg;
        if (reset)
            expected_valid = '0;
        else if (send) begin
            arg_at[cycle+16] = arg;
            expected_valid[cycle+16] = 1;
        end

        @(posedge clk);
        #1; // sample after register updates
        if (valid_o !== expected_valid[cycle])
            $fatal(1, "cycle %0d: unexpected valid_o=%b", cycle, valid_o);
        if (valid_o) begin
            root = y;
            next_root = root + 1;
            if ($isunknown(y) || root > 65535 ||
                root*root > arg_at[cycle] || next_root*next_root <= arg_at[cycle])
                $fatal(1, "cycle %0d: x=%h y=%h", cycle, arg_at[cycle], y);
            if (checked < 3)
                $display("edge %0d: x=%0d y=%0d", cycle, arg_at[cycle], y);
            checked++;
        end
        cycle++;
    endtask

    initial begin
        tick(1, 0, 0);
        tick(0, 1, 100);
        tick(0, 1, 81);
        tick(0, 1, 36);
        tick(0, 0, 0);
        tick(0, 1, 0);
        tick(0, 1, 32'hfffe0000);
        tick(0, 1, 32'hfffe0001);
        tick(0, 1, 32'hffffffff);
        repeat (32) tick(0, 1, $urandom);
        tick(1, 1, 123); // discard in-flight inputs, ignore this input
        repeat (1000) tick(0, $urandom_range(3) != 0, $urandom);
        repeat (16) tick(0, 0, 0);
        $display("PASS: %0d cycles, %0d results", cycle, checked);
        $finish;
    end
endmodule
