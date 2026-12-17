// Defence against A4 (bit flip, early Valid), built on the A3 defence.
//
// A4 flips any set of state bits on one clock edge. Because every mask is
// tried, some flip always turns the correct next state exactly into UNLOCKED
// (e.g. WAIT 0101 ^ 1001 = UNLOCKED 1100), and UNLOCKED holds until reset,
// so a wrong password, or no password at all, opens the FSM. No state
// encoding can stop this: the attacker can reach any value of the register.
//
// Countermeasure: SCFI's state/control-signal consistency check (Nasahl et
// al., ASP-DAC 2023), applied to UNLOCKED. In SCFI the next state is derived
// from the current state and the control signal of the transition taken, so
// a state reached without its edge is an error. UNLOCKED has two legal
// edges: COMPARE --match--> UNLOCKED, and its own self-loop once it was
// legally entered:
//   * The edge condition is registered as granted: set when COMPARE sees a
//     matching password, kept while the FSM stays legally UNLOCKED, cleared
//     on reset and on any other edge.
//   * UNLOCKED without granted means it was reached without a matching
//     password: fault_detected rises in the same cycle, the unlocked output
//     stays low, and the FSM moves to the terminal ERROR state.
// Kept from earlier defences: even-weight state codewords with non-codewords
// sent to ERROR (A1), the rst/IDLE re-lock check and the gated unlocked
// output (A2), and the Data Input check on COMPARE (A3).

module pw_fsm #(
    parameter [7:0] SECRET = 8'hA5
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       valid,        // 1 when 'in' holds a password attempt
    input  wire [7:0] in,
    output wire       unlocked,
    output wire       fault_detected
);

    // Even-weight codewords, minimum Hamming distance 2 (from the A1 defence).
    localparam [3:0] S_IDLE     = 4'b0011,  // locked, waiting
                     S_WAIT     = 4'b0101,  // waiting for a password
                     S_COMPARE  = 4'b0110,  // password captured, checking it
                     S_FAIL     = 4'b1010,  // wrong password
                     S_UNLOCKED = 4'b1100,  // access granted (holds until reset)
                     S_ERROR    = 4'b1001;  // fault detected (holds until reset)

    reg [3:0] state;
    reg [7:0] pw_reg;                    // captured attempt
    reg       rst_seen;                  // rst was asserted on the last edge
    reg       captured;                  // last edge was WAIT --valid--> COMPARE
    reg       granted;                   // last edge was a legal edge into UNLOCKED

    wire match   = (pw_reg == SECRET);
    wire capture = (state == S_WAIT) && valid;

    // A1: the register holds an operating state.
    reg state_ok;
    always @(*) begin
        case (state)
            S_IDLE, S_WAIT, S_COMPARE, S_FAIL, S_UNLOCKED: state_ok = 1'b1;
            default:                                       state_ok = 1'b0;
        endcase
    end

    // A2: the state agrees with the reset that was just applied.
    wire relock_ok   = !rst_seen || (state == S_IDLE);

    // A3: COMPARE is reached only through the Data Input edge.
    wire compare_ok  = (state != S_COMPARE) || captured;

    // A4: UNLOCKED is reached only through a matching comparison.
    wire unlocked_ok = (state != S_UNLOCKED) || granted;

    wire flow_ok = relock_ok && compare_ok && unlocked_ok;

    reg [3:0] next_state;
    always @(*) begin
        if (!flow_ok)
            next_state = S_ERROR;              // state reached without its edge
        else case (state)
            S_IDLE:     next_state = S_WAIT;
            S_WAIT:     next_state = valid ? S_COMPARE : S_WAIT;
            S_COMPARE:  next_state = match ? S_UNLOCKED : S_FAIL;
            S_FAIL:     next_state = S_IDLE;
            S_UNLOCKED: next_state = S_UNLOCKED;
            default:    next_state = S_ERROR;  // S_ERROR and every non-codeword
        endcase
    end

    always @(posedge clk) begin
        rst_seen <= rst;
        if (rst) begin
            state    <= S_IDLE;
            pw_reg   <= 8'h00;
            captured <= 1'b0;
            granted  <= 1'b0;
        end else begin
            state    <= next_state;
            captured <= capture;
            granted  <= (state == S_COMPARE && match)
                     || (state == S_UNLOCKED && granted);
            if (capture) pw_reg <= in;
        end
    end

    assign fault_detected = ~state_ok | ~flow_ok;
    assign unlocked       = (state == S_UNLOCKED) & ~fault_detected;

endmodule
