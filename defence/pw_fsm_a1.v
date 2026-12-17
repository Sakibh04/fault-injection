// Defence against A1 (clock glitch, skip Data Input).
//
// A1 glitches the state flip-flops on one clock edge: the flip-flops in the
// glitch mask keep their old value, so the register holds a mix of the
// current state and the next state. In the clean FSM, FAIL (011) -> IDLE (000)
// can come out as 010 = COMPARE, which re-checks the old password without
// a new one being entered.
//
// Countermeasure: the state-protection part of SCFI (Nasahl et al., ASP-DAC
// 2023):
//   * States are encoded with minimum Hamming distance N = 2 (SCFI's
//     requirement R2), here as 4-bit even-weight codewords.
//   * Each legal transition changes exactly 2 bits. A glitch that keeps old
//     values on only some of those bits leaves a single bit changed, an
//     odd-weight word that is not a valid state. A glitch on all of them, or
//     on none, gives the old or the new state, which does no harm.
//   * Any non-codeword sends the FSM to a terminal ERROR state, as SCFI's
//     default branch does, and raises fault_detected in the same cycle.
//     Only rst leaves ERROR.
// SCFI's protected next-state function (MDS diffusion with modifiers) and
// its encoded control signals are left out: A1 faults only the state
// register, not the transition logic or its inputs.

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

    // Even-weight codewords, minimum Hamming distance 2. Every legal
    // transition is between codewords exactly 2 bits apart:
    //   IDLE->WAIT, WAIT->COMPARE, COMPARE->FAIL, COMPARE->UNLOCKED, FAIL->IDLE
    localparam [3:0] S_IDLE     = 4'b0011,  // locked, waiting
                     S_WAIT     = 4'b0101,  // waiting for a password
                     S_COMPARE  = 4'b0110,  // password captured, checking it
                     S_FAIL     = 4'b1010,  // wrong password
                     S_UNLOCKED = 4'b1100,  // access granted (holds until reset)
                     S_ERROR    = 4'b1001;  // fault detected (holds until reset)

    reg [3:0] state;
    reg [7:0] pw_reg;                    // captured attempt

    wire match = (pw_reg == SECRET);

    reg [3:0] next_state;
    always @(*) begin
        case (state)
            S_IDLE:     next_state = S_WAIT;
            S_WAIT:     next_state = valid ? S_COMPARE : S_WAIT;
            S_COMPARE:  next_state = match ? S_UNLOCKED : S_FAIL;
            S_FAIL:     next_state = S_IDLE;
            S_UNLOCKED: next_state = S_UNLOCKED;
            default:    next_state = S_ERROR;  // S_ERROR and every non-codeword
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state  <= S_IDLE;
            pw_reg <= 8'h00;
        end else begin
            state <= next_state;
            if (state == S_WAIT && valid) pw_reg <= in;
        end
    end

    // Raised as soon as the register holds anything but an operating state,
    // so a glitched value is flagged in the cycle it appears.
    reg state_ok;
    always @(*) begin
        case (state)
            S_IDLE, S_WAIT, S_COMPARE, S_FAIL, S_UNLOCKED: state_ok = 1'b1;
            default:                                       state_ok = 1'b0;
        endcase
    end

    assign unlocked       = (state == S_UNLOCKED);
    assign fault_detected = ~state_ok;

endmodule
