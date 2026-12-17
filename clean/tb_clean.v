// Clean-system testbench. No fault injection here.
// Usage: vvp sim +pw=a5   (correct password)   or   vvp sim +pw=00   (wrong)
`timescale 1ns/1ps
module tb_clean;
    reg        clk = 0, rst = 1, valid = 0;
    reg  [7:0] in = 8'h00;
    wire       unlocked, fault_detected;
    integer    pw_attempt;
    integer    ever_unlocked;

    pw_fsm dut (.clk(clk), .rst(rst), .valid(valid), .in(in),
                .unlocked(unlocked), .fault_detected(fault_detected));

    always #5 clk = ~clk;

    // Record whether 'unlocked' was ever asserted during the run.
    always @(posedge clk) if (unlocked) ever_unlocked = 1;

    initial begin
        if (!$value$plusargs("pw=%h", pw_attempt)) pw_attempt = 8'h00;
        ever_unlocked = 0;
        $dumpfile("clean.vcd");
        $dumpvars(0, tb_clean);

        repeat (2) @(negedge clk);
        rst = 0;
        // IDLE -> WAIT takes one cycle; then present the attempt.
        repeat (2) @(negedge clk);
        in = pw_attempt[7:0]; valid = 1;
        @(negedge clk);
        valid = 0; in = 8'h00;
        repeat (6) @(negedge clk);

        $display("RESULT pw=%02h unlocked=%0d detected=%0d",
                 pw_attempt[7:0], ever_unlocked, fault_detected);
        $finish;
    end
endmodule
