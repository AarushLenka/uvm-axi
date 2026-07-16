# CLAUDE.md — UVM AXI4-Lite Verification (DV Project)

## Who you're working with

I'm a final-year ECE student who has finished Verilog fundamentals and is currently learning SystemVerilog; this is my first real UVM project. I'm building this as a portfolio project for design verification internship/entry-level applications (NVIDIA, Intel, AMD, Marvell-tier). **My primary goal is learning UVM methodology deeply enough to explain it in an interview, not just producing a passing testbench.**

## Environment

- I'm currently working **locally** on my own machine, where you have full file and git access. This is where I write and iterate on the DUT/UVM code with your help.
- I do **not** have Cadence Xcelium or IMC locally — those only exist on a college server I access via SSH. I will periodically push this repo (or copy the relevant files) to that server myself to actually compile and run simulations, then bring results (logs, coverage reports, waveform screenshots) back into this repo afterward.
- **This means: you can write RTL/UVM/sequences and reason about expected behavior, but you cannot actually run `xrun` or view real simulation/coverage output — there's no tool access here.** When a step's checkpoint requires actually running something, say so explicitly, tell me the exact command and `+UVM_TESTNAME`/verbosity flags to use, and what output/log content to look for, then wait for me to paste back results before we continue. Don't claim a test "passes" or coverage "is closed" — only I can confirm that once I've run it on the server.
- **You do have full git access here — use it.** Run `git init`, `git add`, `git commit`, branch, and tag directly as we complete each step, using the conventions below. I'll handle getting the repo onto the server separately when it's time to run tools there.

## What this project is

A full UVM 1.2 verification environment (agents, scoreboard, functional coverage, UVM register model/RAL, virtual sequences) verifying an AXI4-Lite memory-mapped register + SRAM controller DUT, including deliberate randomized protocol-violation/error injection so the environment proves it can catch real bugs, not just confirm the happy path.

### Why AXI4-Lite, not full AXI4
Full AXI4 (bursts, out-of-order transaction IDs, exclusive access) is a multi-month effort at a real company. AXI4-Lite keeps the 5-channel handshake structure and the core protocol rules while staying scoped for a solo project. If I ask, remind me this is a deliberate, documented scoping decision — not a shortcut I'm hiding.

## Folder structure (create first if it doesn't exist)

```
uvm-axi-verification/
├── rtl/
│   ├── axi_if.sv
│   └── axi_lite_mem_ctrl.sv       # DUT
├── uvm/
│   ├── seqlib/
│   │   ├── axi_transaction.sv
│   │   ├── axi_base_seq.sv
│   │   ├── reset_seq.sv
│   │   ├── single_write_read_seq.sv
│   │   ├── register_walk_seq.sv
│   │   ├── error_injection_seq.sv
│   │   └── random_stress_seq.sv
│   ├── agents/
│   │   ├── axi_sequencer.sv
│   │   ├── axi_driver.sv
│   │   ├── axi_monitor.sv
│   │   └── axi_agent.sv
│   ├── env/
│   │   ├── axi_scoreboard.sv
│   │   ├── axi_coverage.sv
│   │   └── axi_env.sv
│   ├── reg_model/
│   │   ├── axi_reg_block.sv
│   │   └── reg2axi_adapter.sv
│   └── tests/
│       └── axi_test_lib.sv
├── sim/
│   ├── scripts/
│   └── logs/             (gitignored)
├── docs/
├── .gitignore
└── README.md
```

## Commenting standard — the most important instruction here

**Every UVM class and every DUT/interface file must teach the concept, not just document syntax.** This project is my introduction to UVM, so be more thorough here than you'd normally be:

- For every new UVM base class we extend for the first time (`uvm_sequence_item`, `uvm_driver`, `uvm_monitor`, `uvm_agent`, `uvm_scoreboard`, `uvm_subscriber`, `uvm_env`, `uvm_test`, `uvm_reg`, `uvm_reg_adapter`), add a short comment block the first time it's used explaining: what this base class is for, what phases/methods I'm expected to override, and why UVM structures things this way instead of a plain SV class. Example:
  ```systemverilog
  // WHAT IS uvm_driver: a UVM component that pulls sequence_items off a sequencer (via
  // seq_item_port.get_next_item) and converts each one into real pin-level wiggling on the DUT
  // interface. It's separated from uvm_sequence on purpose: sequences describe WHAT to send
  // (protocol-agnostic), drivers describe HOW to send it (protocol-specific pin toggling). This
  // separation is what lets you reuse the same sequence against a different driver/interface later.
  ```
- For every macro (`\`uvm_object_utils_begin/end`, `\`uvm_component_utils`, `\`uvm_info`, `\`uvm_error`, `\`uvm_field_int`, etc.) the first time it appears: explain what it expands to / what it buys you (factory registration, automatic copy/compare/print, etc.).
- For every `uvm_analysis_port`/`uvm_analysis_imp`/`uvm_analysis_export` connection: comment on what data flows which direction and why (this is a common source of confusion — be explicit).
- For protocol-specific logic (AXI handshake timing, valid/ready discipline, clocking block skew): explain the *protocol rule* being implemented, not just the SV syntax — e.g., why `*valid` must stay asserted until `*ready` is seen, and what breaks if you deassert early.
- For the scoreboard's reference model: explicitly comment on why it's a plain associative array and NOT reimplemented RTL logic — this independence is the whole point of a scoreboard and I need to be able to explain why in an interview.
- For RAL (`uvm_reg`/`uvm_reg_field`): explain access policies (RW/RO/WO/W1C) as you use them, and explain what built-in sequences like `uvm_reg_hw_reset_seq` and `uvm_reg_bit_bash_seq` actually check under the hood.
- After generating any non-trivial class or block, explain it to me in chat before moving on — don't silently chain multiple steps of code generation without checking in.

## Git conventions (run these directly)

Branch per step: `feature/<short-name>`. Create before starting a step, commit as we go, merge to `main` with `--no-ff` once the step's checkpoint is met.
Commit format: `[rtl|uvm|tb|docs] short description`, e.g.:
```
[rtl] implement axi_lite_mem_ctrl DUT and axi_if with clocking blocks
[uvm] add axi_transaction sequence item with address constraints
[uvm] add axi_scoreboard with independent shadow-memory reference model
```
Tags: `p2-v1.0-smoke` (env assembled, smoke test passing end-to-end), `p2-v2.0-verified` (coverage closed, bug-hunt demonstrated). Only apply these once I've confirmed on the server that the relevant run actually passed/closed — don't tag based on code that "should" work.

## `.gitignore` — create immediately
`*.log`, `xcelium.d/`, `*.vdb`, `*.diag`, `INCA_libs/`, `.DS_Store`, `*.swp`. Do NOT ignore `docs/` report exports or waveform screenshots.

---

## Build order — follow in sequence, checkpoint before advancing

### Step 0 — DUT first, in isolation, no UVM yet
Build `axi_if.sv` (5 AXI4-Lite channels + two clocking blocks — `drv_cb` for driving with correct output skew, `mon_cb` for `#1step` sampling). Explain clocking blocks here specifically: why separate blocks for driving vs. monitoring, what skew means, why getting this wrong causes race conditions.

Build `axi_lite_mem_ctrl.sv`: address decode to {register bank, SRAM}, SLVERR on out-of-range address, programmable wait-state counter.

Write a throwaway plain-SV smoke test (`tb_dut_smoke.sv`, not part of the UVM tree) — one write, one read, no UVM overhead — to confirm the DUT itself works before any UVM class exists. Explain why this order matters (don't debug DUT bugs and UVM plumbing simultaneously).

### Step 1 — Transaction class
`axi_transaction.sv extends uvm_sequence_item`. Fields: addr, data, strb, is_write, resp, wait_state_hint. Base transaction has no address-legality constraint; legality constraints get applied per-sequence via inline `randomize() with {}` later — explain why this separation is cleaner than one constraint block with enable/disable toggles.

Get `\`uvm_object_utils_begin/end` field registration right now (needed for scoreboard's `compare()` later).

Checkpoint: bare `initial` block randomizing the transaction 20 times, confirm constraints hold, explain what you're checking.

### Step 2 — Sequencer, driver, first sequence (write path only)
`axi_sequencer.sv` — mostly boilerplate, explain briefly why so little code is needed here.
`axi_driver.sv extends uvm_driver #(axi_transaction)` — implement `drive_write` task with correct AW/W/B channel handshake timing. This is the core learning content of this step — comment the handshake discipline in detail (the "don't deassert valid one cycle too early" bug class specifically).

`axi_base_seq.sv`, `reset_seq.sv`, `single_write_read_seq.sv` (write half only for now).

Checkpoint: minimal env (sequencer+driver+DUT only), run reset then one write, I'll check the waveform in SimVision myself — tell me what to look for.

### Step 3 — Read path + agent wrapper
Extend driver with `drive_read`. Extend the sequence to write-then-read-same-address.
`axi_agent.sv extends uvm_agent` — explain the active/passive agent concept and why we're building it active-only for now with an `is_active` config hook for later reuse.

### Step 4 — Monitor
`axi_monitor.sv extends uvm_monitor` with two forked processes (write and read channel reconstruction), each publishing via `uvm_analysis_port`. Explain the AW/W pairing problem explicitly (address phase and data phase can complete on different cycles even in AXI4-Lite) and the simplifying assumption we're making (non-pipelined, one outstanding transaction) — note this as a documented extension point for full AXI4.

Checkpoint: connect monitor to a throwaway `uvm_subscriber` that just `$display`s received transactions, confirm reconstruction is correct.

### Step 5 — Scoreboard
`axi_scoreboard.sv extends uvm_scoreboard`, `uvm_analysis_imp` receiving from monitor, internal shadow-memory associative array as reference model. Explain reset-value handling for reads to never-written addresses as a real corner case.

Checkpoint: wire into a real `axi_env.sv` (build this now even though it's incomplete), run the write-read sequence, confirm zero mismatches — then deliberately corrupt one value in a test sequence and confirm the scoreboard DOES flag it. Explain why proving your checker isn't silently green matters.

### Step 6 — Coverage subscriber
`axi_coverage.sv extends uvm_subscriber #(axi_transaction)`. Covergroup: address range bins, response type bins, direction, and a cross of direction×response (did we see write+SLVERR AND read+SLVERR both?). Explain what a `cross` coverpoint buys you over two separate coverpoints.

### Step 7 — Env assembly + first full test
`axi_env.sv`: wire agent → scoreboard and agent → coverage via analysis port connects in `connect_phase`. `axi_test_lib.sv`: `axi_smoke_test`. Get a full `+UVM_TESTNAME=axi_smoke_test` run clean through Xcelium (I'll run it, you help me interpret output) before RAL or error injection. Tag `p2-v1.0-smoke`.

### Step 8 — Register model (RAL)
`axi_reg_block.sv`: `uvm_reg`-derived classes per DUT register with correct access policies (explain RW/RO/WO/W1C as you assign them). `reg2axi_adapter.sv extends uvm_reg_adapter`: implement `reg2bus`/`bus2reg` — explain this is mechanical translation, not a design problem.

Run built-in `uvm_reg_hw_reset_seq` first (cheapest check), then `uvm_reg_bit_bash_seq` — explain what bit-bashing actually verifies and why it exposes access-policy mistakes fast.

### Step 9 — Error injection + random stress + virtual sequence
`error_injection_seq.sv`: illegal address, write-to-read-only-register, zero-idle-gap back-to-back transactions. `random_stress_seq.sv`: unconstrained mixed traffic.
Virtual sequence orchestrating reset → register walk → random stress → error injection as one top-level regression. Explain what a virtual sequencer buys you over calling sequences directly.

### Step 10 — The intentional bug (don't skip this — it's the differentiator)
Help me temporarily break the DUT's SLVERR decode (e.g., off-by-one on the address boundary). Run the full regression, confirm the scoreboard catches it. Help me capture the UVM_ERROR text and identify what to screenshot in SimVision. Then help me revert and confirm clean pass. Explain in prose why this before/after story matters more than a coverage percentage.

### Step 11 — Coverage closure
Run regression across seeds, merge in IMC (I'll run the tool, you help me interpret the report), identify holes, add 2–3 targeted directed sequences. Document exact before/after coverage numbers. Tag `p2-v2.0-verified`.

### Step 12 — Documentation
Help me draft `README.md`: architecture diagram, how-to-run, results table, and the bug-hunt writeup front and center.

---

## When I ask questions mid-build

If I ask "why," "what does this do," or "explain this," treat that as the actual task and stop generating new code until I'm satisfied with the explanation. Since this is my first UVM project, assume I need more scaffolding on methodology concepts (phases, factory, config_db, TLM ports) than on plain SystemVerilog syntax, which I already know.
