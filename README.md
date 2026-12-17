# Fault injection on a password-check FSM

We attack a small Verilog password checker by injecting faults into its state register, then defend it and attack it again. All of this is done in simulation.

The work runs in four rounds. Each round attacks the current version of the design, and the next version is written to stop that attack:

```
clean ──A1──> pw_fsm_a1 ──A2──> pw_fsm_a2 ──A3──> pw_fsm_a3 ──A4──> pw_fsm_a4 (final)
```

**Result:** every attack succeeded on the version it was aimed at, and none of the four succeeds on the final version.

| | Based on |
|---|---|
| Attacks | Nahiyan et al., *Security-Aware FSM Design Flow for Identifying and Mitigating Vulnerabilities to Fault Attacks*, IEEE TCAD 2019 [[1]](#references) |
| Defence | Nasahl et al., *SCFI: State Machine Control-Flow Hardening Against Fault Attacks*, DATE 2023 [[2]](#references) |

## The four questions

**1. What weakness does the attack exploit?**
The FSM trusts whatever value is in its state register. It never checks that the state was reached by a legal transition, so changing a few state bits on one clock edge is enough to skip a step.

**2. What observable effect proves that the attack worked?**
- **A2 and A4:** the `unlocked` output goes high when it should be locked and only a wrong password has been entered since.
- **A1 and A3:** the FSM enters `COMPARE` without a new password being entered, and does not flag it. The testbench sees this by reading the internal state.

With no fault injected, neither effect occurs. The testbench checks this before every attack.

**3. How does the published defence attempt to stop or detect it?**
SCFI ties each state to the transition that should have led to it, so a state reached any other way is treated as an error. We apply that idea in four steps: spaced-out state codes, then a check on each sensitive state. A violation raises `fault_detected`, keeps `unlocked` low and sends the FSM to an `ERROR` state until reset.

**4. What happens when the same attack is applied after the defence?**
It stops working. Each attack drops to 0 successes out of 150 faults on the version written to stop it, and all four stay at 0 on the final version.

## The system

`pw_fsm` takes an 8-bit password and raises `unlocked` if it matches (`A5` in our tests).

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> WAIT
    WAIT --> COMPARE: valid
    COMPARE --> UNLOCKED: match
    COMPARE --> FAIL: no match
    FAIL --> IDLE
    UNLOCKED --> UNLOCKED: until reset
```

The paper attacks a SHA-256 controller. Our FSM has equivalent steps, so we carried over its two goals:

| Goal in the paper | In our FSM |
|---|---|
| Skip *Data Input* | Run a comparison without a new password |
| Reach *Valid* early | Be unlocked without the correct password |

## The attacks

We combine two ways of injecting a fault with the two goals:

- **Clock glitch:** some flip-flops miss the clock edge and keep their old value. This can only affect bits that were about to change.
- **Bit flip:** chosen bits are inverted, as with a laser. This can affect any bit, so it is the stronger method.

| Attack | Method | Goal | Example on the clean FSM |
|---|---|---|---|
| A1 | Clock glitch | Skip password entry | `FAIL (011) → IDLE (000)` becomes `010` = `COMPARE`, so the old password is checked again |
| A2 | Clock glitch | Stay unlocked | After a real user unlocks, the reset that should re-lock the FSM is missed and it stays `UNLOCKED` |
| A3 | Bit flip | Skip password entry | `IDLE → WAIT (001)` becomes `010` = `COMPARE` |
| A4 | Bit flip | Unlock | `IDLE → WAIT (001)` becomes `100` = `UNLOCKED` |

A glitch cannot unlock the clean FSM from a locked state, because only `UNLOCKED` has its top bit set. A2 therefore targets the re-lock step instead.

Each attack injects **one fault per run** and tries every combination of 10 clock cycles and every bit mask: 70 faults on the 3-bit clean FSM, and 150 on the 4-bit defended versions.

## The defences

Each version keeps the checks from the one before it.

| Version | Stops | What it adds | Why it works |
|---|---|---|---|
| `pw_fsm_a1` | A1 | 4-bit state codes that differ in at least 2 bits; invalid codes go to `ERROR` | Normal transitions change exactly 2 bits. If only one is late, the result is an invalid code |
| `pw_fsm_a2` | A2 | `rst_seen`: was a reset just applied? | After a reset, only `IDLE` is accepted |
| `pw_fsm_a3` | A3 | `captured`: was a password just entered? | `COMPARE` is accepted only straight after password entry |
| `pw_fsm_a4` | A4 | `granted`: did the password match? | `UNLOCKED` is accepted only after a matching comparison |

This is a **simplified version of SCFI**. We use its state encoding and its idea of checking states against control signals. We leave out its hardened next-state logic and its encoded control signals.

## Results

### Each round, before and after its defence

| Round | Attack | Version attacked | Successes before | Successes after | Faults detected, before → after |
|---|---|---|---|---|---|
| 1 | A1 | clean | 2 / 70 | **0 / 150** (`a1`) | 0 → 40 |
| 2 | A2 | `a1` | 1 / 150 | **0 / 150** (`a2`) | 51 → 55 |
| 3 | A3 | `a2` | 8 / 150 | **0 / 150** (`a3`) | 110 → 119 |
| 4 | A4 | `a3` | 10 / 150 | **0 / 150** (`a4`) | 119 → 129 |

None of the successful faults was detected before its defence was added. Faults that are neither successful nor detected did not reach the attack's goal, for example because they hit bits that a glitch could not change.

### Clean design against final design

| | Clean | Final (`a4`) |
|---|---|---|
| A1 successes | 2 / 70 (2.9%) | 0 / 150 |
| A2 successes | 4 / 70 (5.7%) | 0 / 150 |
| A3 successes | 8 / 70 (11.4%) | 0 / 150 |
| A4 successes | 10 / 70 (14.3%) | 0 / 150 |
| Correct password (`A5`) unlocks | yes | yes |
| Wrong password (`3C`) unlocks | no | no |
| Flip-flops in the RTL | 11 | 15 |
| Extra clock cycles to unlock | – | none |

### What the comparison shows

- **Stopping one attack does not stop the next.** The A1 encoding rejects invalid states, but A2, A3 and A4 all land on valid ones.
- **Encoding helps against glitches but not against bit flips.** An attacker who can flip any bits can reach any state code. Stopping A3 and A4 required checking how the state was reached.

## Limitations

- **Only single faults on the state register are covered by A1–A4.** We also tried some other faults on the final design with a wrong password. These were one-off checks and are not part of the repository's testbench:

  | Fault on `pw_fsm_a4` | Unlocked | Detected |
  |---|---|---|
  | Flip `granted` alone | 0 / 10 | – |
  | Flip `granted` **and** the state bits together | **10 / 150** | none of the 10 |
  | Flip bits of the stored password | **1 / 2550** | no |
  | Force `match` to 1 for one cycle | **1 / 10** | no |

  The final design is therefore not secure against faults in general. Full SCFI protects more than we do here.
- **Simulation only.** Faults are written straight into the registers. We did not model real timing, voltage or laser effects, so the percentages are shares of the faults we tried, not the chance of success on a real chip.
- **The attacker is idealised.** We assume they can pick the exact clock cycle and bits.
- **A2 assumes a one-cycle reset pulse.** If reset is held longer, the next clock edge can still lock the FSM.
- **A1 and A3 do not unlock the FSM by themselves.** They show that a step can be skipped, and the password compared is the old or empty one.
- **A fault can still block a real user.** Detection locks the FSM in `ERROR` until it is reset.
- **Cost is only partly measured.** We counted flip-flops but did not synthesise the design, so area and timing are unknown.

## Running it

You need [Icarus Verilog](https://github.com/steveicarus/iverilog) and a POSIX shell. On Windows with MSYS2, use the UCRT64 terminal:

```sh
pacman -S mingw-w64-ucrt-x86_64-iverilog
```

Then, from the repository root:

```sh
sh testbench_or_experiments/run.sh A1                        # attack the clean FSM
sh testbench_or_experiments/run.sh A1 defence/pw_fsm_a1.v    # attack a defended version
```

The first argument is `A1`, `A2`, `A3` or `A4`. Each run prints its result and saves it to `results/<attack>_<design>.txt`.

How to read a result line:

```
A1 clock glitch skip Data Input : 2/70 faults succeeded, 0 detected  (e.g. cycle 4, mask 2: 3->0 became 2)
```

Here 2 of 70 faults worked and none was detected. In the example, a fault in cycle 4 on bit mask 2 turned the transition from state 3 to state 0 into state 2.

## Repository layout

| Path | Contents |
|---|---|
| [clean/](clean/) | Unprotected FSM and its normal-operation testbench |
| [attack/tb_attacks.v](attack/tb_attacks.v) | The four attacks |
| [defence/](defence/) | The four defended versions, `pw_fsm_a1.v` to `pw_fsm_a4.v` |
| [testbench_or_experiments/run.sh](testbench_or_experiments/run.sh) | Runs one attack against one design |
| [results/](results/) | Saved output of each run |

All versions have the same module name and ports, so the same testbenches work on each. A new defence must also keep the internal names `state`, `pw_reg`, `S_COMPARE` and `SECRET`, which the attack testbench reads.

## References

1. A. Nahiyan, F. Farahmandi, P. Mishra, D. Forte and M. Tehranipoor, "Security-Aware FSM Design Flow for Identifying and Mitigating Vulnerabilities to Fault Attacks," *IEEE Transactions on Computer-Aided Design of Integrated Circuits and Systems*, vol. 38, no. 6, pp. 1003–1016, 2019. [doi:10.1109/TCAD.2018.2834396](https://doi.org/10.1109/TCAD.2018.2834396)
2. P. Nasahl, M. Unterguggenberger, R. Nagpal, R. Schilling, D. Schrammel and S. Mangard, "SCFI: State Machine Control-Flow Hardening Against Fault Attacks," *Design, Automation & Test in Europe (DATE)*, 2023. [doi:10.23919/DATE56975.2023.10137038](https://doi.org/10.23919/DATE56975.2023.10137038), [arXiv:2208.01356](https://arxiv.org/abs/2208.01356)
