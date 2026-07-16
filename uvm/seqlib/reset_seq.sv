//-------------------------------------------------------------------------
// File: reset_seq.sv
// Description: Reset sequence — places aresetn into config_db for later use.
//              The actual reset is driven from the testbench init block (Step 2).
//
// LEARNING GOALS:
//   - How a sequence can interact with DUT reset via config_db.
//   - Why a reset sequence is separate from stimulus sequences.
//
// NOTE: In Step 2, reset is handled in the testbench init block.
//       This sequence exists as a reusable UVM pattern for virtual sequences
//       (Step 9) where reset is orchestrated as part of a sequence hierarchy.
//
// RESET IN UVM:
//   In a fully UVM testbench, reset is driven via a virtual sequencer that
//   controls a dedicated reset interface signal.  This sequence places the
//   reset value in config_db at the top level, where a monitor or
//   signal-driven UVM component picks it up and drives the physical pin.
//   The testbench (not this sequence) drives the actual aresetn signal
//   because sequences cannot directly access module-level signals.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class reset_seq extends uvm_sequence #(axi_transaction);

  `uvm_object_utils(reset_seq)

  int reset_cycles;

  function new(string name = "reset_seq");
    super.new(name);
    reset_cycles = 5; // default: 5 clock cycles of reset
  endfunction

  virtual task body();
    logic aresetn_sig;

    `uvm_info("reset_seq", $sformatf("Applying reset for %0d cycles...", reset_cycles), UVM_MEDIUM)

    // In a full UVM reset sequence, this would set the reset signal via
    // config_db at a top-level path that the physical driver reads.
    // For Step 2, the testbench init block handles this directly.
    aresetn_sig = 1'b0;
    uvm_config_db #(logic)::set(get_sequencer(), "", "aresetn_i", aresetn_sig);

    `uvm_info("reset_seq", $sformatf("Reset driven low for %0d cycles (via config_db)", reset_cycles), UVM_MEDIUM)
    `uvm_info("reset_seq", "Note: Step 2 testbench drives aresetn directly in its init block", UVM_MEDIUM)
  endtask

endclass : reset_seq