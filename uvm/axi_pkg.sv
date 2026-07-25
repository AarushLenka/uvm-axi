//-------------------------------------------------------------------------
// File: axi_pkg.sv
// Description: Package wrapping every UVM tb class for this project.
//
// WHY A PACKAGE (the real reason this file exists):
//   Xcelium compiles each file on the filelist as its OWN compilation unit.
//   A class declared at $unit scope in axi_transaction.sv is PRIVATE to that
//   unit -- it is NOT visible in axi_driver.sv, the sequences, or the
//   testbench, even though they all `import uvm_pkg::*`.  uvm_pkg works across
//   units precisely because it IS a package.  Wrapping our tb classes in
//   `axi_pkg` gives them the same cross-unit visibility: `import axi_pkg::*`
//   in any file makes every class here (axi_transaction, axi_sequencer,
//   axi_driver, the sequences) reachable from that file's scope.
//
//   Lesson: in UVM, the env (agents, sequences, transaction, scoreboard) lives
//   in a package; the test + tb module live outside the package and import it.
//   That is why every real UVM testbench starts with `import my_env_pkg::*;`.
//
// HOW THIS IS BUILT:
//   The package body `include`s each class file.  Preprocessor `include pastes
//   the file contents verbatim inside the package, so each class becomes a
//   member of axi_pkg (axi_pkg::axi_transaction, axi_pkg::axi_driver, ...).
//   Include order matters: transaction first (everything depends on it),
//   then sequencer/driver/monitor, then agent (which references those
//   children), then env components, then sequences, then tests.
//
//   NOTE on the per-file `import uvm_pkg::*` / `include uvm_macros.svh`:
//   each class file keeps its own import/include at the top.  When pasted
//   inside this package they land inside the package body -- multiple
//   `import uvm_pkg::*;` are legal in SV, and uvm_macros.svh is guarded
//   against double-include.  Harmless and lets those files also compile
//   standalone if ever needed.
//-------------------------------------------------------------------------
`include "uvm_macros.svh"
package axi_pkg;
  import uvm_pkg::*;

  `include "uvm/seqlib/axi_transaction.sv"
  `include "uvm/agents/axi_sequencer.sv"
  `include "uvm/agents/axi_driver.sv"
  `include "uvm/agents/axi_monitor.sv"
  `include "uvm/agents/axi_agent.sv"
  `include "uvm/env/axi_scoreboard.sv"
  `include "uvm/env/axi_coverage.sv"
  `include "uvm/env/axi_env.sv"
  `include "uvm/seqlib/axi_base_seq.sv"
  `include "uvm/seqlib/reset_seq.sv"
  `include "uvm/seqlib/single_write_seq.sv"
  `include "uvm/seqlib/single_read_seq.sv"
  `include "uvm/seqlib/single_write_read_seq.sv"
  `include "uvm/tests/axi_test_lib.sv"

endpackage : axi_pkg
