#!/bin/sh
# Runs ONE attack against ONE design.
#
#   sh testbench_or_experiments/run.sh A1                    attacks the clean FSM
#   sh testbench_or_experiments/run.sh A1 defence/NAME.v     attacks that design
#
# A target has the same module name and ports as clean/pw_fsm.v. The attack
# testbench also reads dut.state, dut.pw_reg, dut.S_COMPARE and dut.SECRET, so
# defences must keep those names. Needs Icarus Verilog on PATH.
set -e
usage="usage: sh $0 A1|A2|A3|A4 [target.v]"
attack=$1
target=${2:-clean/pw_fsm.v}
case "$attack" in
    A1|A2|A3|A4) ;;
    *) echo "$usage" >&2; exit 1 ;;
esac
cd "$(dirname "$0")/.."
if [ ! -f "$target" ]; then
    echo "no such file: $target" >&2; echo "$usage" >&2; exit 1
fi
out=results/build
mkdir -p "$out"

iverilog -g2012 -o "$out/normal.vvp" "$target" clean/tb_clean.v
iverilog -g2012 -o "$out/attack.vvp" "$target" attack/tb_attacks.v

# Run inside $out so the .vcd waveforms land there.
(
    cd "$out"
    echo "TARGET $target"
    echo "Without a fault:"
    vvp -n normal.vvp +pw=a5 | grep RESULT
    vvp -n normal.vvp +pw=3c | grep RESULT
    echo "Under attack:"
    vvp -n attack.vvp +attack=$attack | grep -v finish
) | tee "results/${attack}_$(basename "$target" .v).txt"
