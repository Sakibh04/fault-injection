// Clean baseline: password-check FSM (no protection).
// Shared interface for clean / attack / defence variants:
//   clk, rst, valid, in[7:0]  -> unlocked, fault_detected
// fault_detected is tied to 0 here; defended variants drive it for real.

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

    // State encoding is isolated here so a defence can swap it
    // (parity bit, distance-coded states, etc.) without touching the logic.
    localparam [2:0] S_IDLE     = 3'd0,  // locked, waiting
                     S_WAIT     = 3'd1,  // waiting for a password
                     S_COMPARE  = 3'd2,  // password captured, checking it
                     S_FAIL     = 3'd3,  // wrong password
                     S_UNLOCKED = 3'd4;  // access granted (holds until reset)

    reg [2:0] state;
    reg [7:0] pw_reg;                    // captured attempt

    wire match = (pw_reg == SECRET);     // fault target: the comparison result

    reg [2:0] next_state;
    always @(*) begin
        case (state)
            S_IDLE:     next_state = S_WAIT;
            S_WAIT:     next_state = valid ? S_COMPARE : S_WAIT;
            S_COMPARE:  next_state = match ? S_UNLOCKED : S_FAIL;
            S_FAIL:     next_state = S_IDLE;
            S_UNLOCKED: next_state = S_UNLOCKED;
            default:    next_state = S_IDLE;   // unused codes 5-7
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

    assign unlocked       = (state == S_UNLOCKED);
    assign fault_detected = 1'b0;        // clean baseline has no detection

endmodule
