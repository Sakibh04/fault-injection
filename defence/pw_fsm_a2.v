// Defence against A2 (clock glitch, early Valid), built on the A1 defence.
//
// A2 lets the real user unlock, then pulses rst for one cycle to lock the
// FSM again and glitches the state flip-flops on that re-lock edge. If they
// keep their old value the FSM stays in UNLOCKED. That is a valid codeword,
// so the A1 encoding cannot see it, and once the rst pulse is gone nothing
// records that a re-lock was requested. A wrong password then finds it open.
//
// Countermeasure: SCFI's state/control-signal consistency check (Nasahl et
// al., ASP-DAC 2023). SCFI computes the next state from the current state
// together with the control signal that drives the transition, so a pairing
// that the control-flow graph does not allow becomes an error. Here the
// control signal is rst:
//   * rst is registered as rst_seen alongside the state.
//   * After an edge with rst asserted, the only legal state is IDLE. Any
//     other state is a broken re-lock transition: fault_detected rises in
//     the same cycle and the FSM moves to the terminal ERROR state.
//   * unlocked is gated with fault_detected, so the glitched UNLOCKED never
//     reaches the output while the alert is raised.
// Kept from the A1 defence: even-weight state codewords (Hamming distance 2),
// with every non-codeword sent to ERROR.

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

    wire match = (pw_reg == SECRET);

    // A1: the register holds an operating state.
    reg state_ok;
    always @(*) begin
        case (state)
            S_IDLE, S_WAIT, S_COMPARE, S_FAIL, S_UNLOCKED: state_ok = 1'b1;
            default:                                       state_ok = 1'b0;
        endcase
    end

    // A2: the state agrees with the reset that was just applied.
    wire relock_ok = !rst_seen || (state == S_IDLE);

    reg [3:0] next_state;
    always @(*) begin
        if (!relock_ok)
            next_state = S_ERROR;              // re-lock edge was faulted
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
            state  <= S_IDLE;
            pw_reg <= 8'h00;
        end else begin
            state <= next_state;
            if (state == S_WAIT && valid) pw_reg <= in;
        end
    end

    assign fault_detected = ~state_ok | ~relock_ok;
    assign unlocked       = (state == S_UNLOCKED) & ~fault_detected;

endmodule
