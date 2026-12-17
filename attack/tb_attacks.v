// Four fault attacks on pw_fsm (after Nahiyan et al., TCAD 2018).
// 2 injection methods (clock glitch, bit flip) x 2 goals.
//
//   A1  clock glitch  skip Data Input : run a comparison with no new password
//   A2  clock glitch  early Valid     : stay unlocked through a re-lock, so a
//                                       wrong password finds it open
//   A3  bit flip      skip Data Input
//   A4  bit flip      early Valid     : unlock with a wrong password
//
// Each attack injects ONE fault into the state flip-flops and tries every
// clock cycle and every bit mask, so it works with any state encoding.
// Run one at a time: vvp sim +attack=A1
// The same testbench is compiled against whichever pw_fsm is being attacked.
`timescale 1ns/1ps
module tb_attacks;
    localparam       GLITCH = 0, FLIP = 1;
    localparam       SKIP_INPUT = 0, EARLY_VALID = 1;
    localparam       CYCLES  = 10;      // clock cycles attacked in each trial
    localparam [7:0] ATTEMPT = 8'h3C;   // wrong password (SECRET is A5)

    reg        clk = 0, rst = 1, valid = 0;
    reg  [7:0] in = 8'h00;
    wire       unlocked, fault_detected;

    pw_fsm dut (.clk(clk), .rst(rst), .valid(valid), .in(in),
                .unlocked(unlocked), .fault_detected(fault_detected));

    always #5 clk = ~clk;

    reg     got_skip, got_unlock, got_detect;
    integer compares;
    integer inj_from, inj_to, inj_bad;   // what the last injected fault did
    reg     relock;                      // 1 for A2

    // One run: reset, enter ATTEMPT once, fault the state at clock 'when'.
    // With 'relock', the real user unlocks first and a one-cycle rst pulse
    // locks the FSM again; the fault window starts at that re-lock edge.
    task trial(input integer method, input integer when, input integer mask);
        integer i, cur, nxt, bad;
        reg     was_compare;
        begin
            @(negedge clk);
            rst = 1; valid = 0; in = 8'h00;
            repeat (2) @(negedge clk);
            rst = 0;
            got_skip = 0; got_unlock = 0; got_detect = 0;
            compares = 0; was_compare = 0;
            inj_from = 0; inj_to = 0; inj_bad = 0;

            if (relock) begin
                @(negedge clk);                      // IDLE -> WAIT
                valid = 1; in = dut.SECRET;
                @(negedge clk);                      // WAIT -> COMPARE
                valid = 0; in = 8'h00;
                @(negedge clk);                      // COMPARE -> UNLOCKED
                if (!unlocked) begin
                    $display("ERROR: the correct password did not unlock");
                    $finish;
                end
                rst = 1;                             // re-lock
            end

            for (i = 0; i < CYCLES; i = i + 1) begin
                if (i == 2) begin valid = 1; in = ATTEMPT; end
                if (i == 3) begin valid = 0; in = 8'h00;   end

                cur = dut.state;
                @(posedge clk); #1;
                nxt = dut.state;

                if (i == when) begin
                    if (method == GLITCH)   // flip-flops in mask are late: keep old bit
                        bad = (nxt & ~mask) | (cur & mask);
                    else                    // flip-flops in mask are inverted
                        bad = nxt ^ mask;
                    dut.state = bad;        // deposit; holds until the next clock
                    inj_from = cur; inj_to = nxt; inj_bad = dut.state;
                end

                @(negedge clk);
                rst = 0;                             // ends the re-lock pulse
                if (fault_detected) got_detect = 1;
                if (unlocked)       got_unlock = 1;

                // A comparison counts only if the design does not reject it.
                if (dut.state == dut.S_COMPARE && !fault_detected) begin
                    if (!was_compare) compares = compares + 1;
                    // Password never captured, or an old one compared again.
                    if (dut.pw_reg !== ATTEMPT || compares > 1) got_skip = 1;
                end
                was_compare = (dut.state == dut.S_COMPARE);
            end
        end
    endtask

    task attack(input [8*2-1:0] tag, input integer method, input integer goal);
        integer when, mask, hits, caught, total;
        integer ex_when, ex_mask, ex_from, ex_to, ex_bad;
        begin
            hits = 0; caught = 0; total = 0;
            relock = (method == GLITCH && goal == EARLY_VALID);

            // Sanity check: with no fault, the goal must not be reached.
            trial(method, -1, 0);
            if (got_skip || got_unlock || got_detect) begin
                $display("ERROR: goal or detection triggered without a fault");
                $finish;
            end

            for (when = 0; when < CYCLES; when = when + 1)
                for (mask = 1; mask < (1 << $bits(dut.state)); mask = mask + 1) begin
                    trial(method, when, mask);
                    total = total + 1;
                    if (got_detect) caught = caught + 1;
                    if (goal == SKIP_INPUT ? got_skip : got_unlock) begin
                        if (hits == 0) begin
                            ex_when = when;    ex_mask = mask;
                            ex_from = inj_from; ex_to = inj_to; ex_bad = inj_bad;
                        end
                        hits = hits + 1;
                    end
                end

            $write("  %s %0s %0s : %0d/%0d faults succeeded, %0d detected",
                   tag,
                   method == GLITCH     ? "clock glitch" : "bit flip    ",
                   goal   == SKIP_INPUT ? "skip Data Input" : "early Valid    ",
                   hits, total, caught);
            if (hits > 0)
                $write("  (e.g. cycle %0d, mask %0d: %0d->%0d became %0d)",
                       ex_when, ex_mask, ex_from, ex_to, ex_bad);
            $write("\n");
        end
    endtask

    reg [8*2-1:0] sel;

    initial begin
        // Exactly one attack per simulation, chosen with +attack=A1..A4.
        if (!$value$plusargs("attack=%s", sel)) sel = "";
        case (sel)
            "A1": attack("A1", GLITCH, SKIP_INPUT);
            "A2": attack("A2", GLITCH, EARLY_VALID);
            "A3": attack("A3", FLIP,   SKIP_INPUT);
            "A4": attack("A4", FLIP,   EARLY_VALID);
            default: $display("ERROR: give +attack=A1, A2, A3 or A4");
        endcase
        $finish;
    end
endmodule
