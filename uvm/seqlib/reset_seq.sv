//-------------------------------------------------------------------------
// File: reset_seq.sv
// Description: Reset sequence — holds aresetn low for N clock cycles.
//
// LEARNING GOALS:
//   - How a sequence interacts with the DUT's reset signal.
//   - Why reset sequences are separate from stimulus sequences.
//   - What "infinite loop in run_phase" means for sequences vs drivers.
//
// HOW RESET WORKS IN UVM + AXI:
//   aresetn is a top-level DUT pin.  In a real testbench the env or test
//   drives it, not the sequence.  But for a standalone smoke test, we
//   drive it from a non-UVM initial block (see tb_step2.sv).
//   This sequence exists as a reusable UVM-controlled reset for later
//   when reset is part of a virtual sequence orchestration.
//
//   In Standalone mode: aresetn driven in init block.
//   In UVM mode: this seq drives config_db "aresetn_i" virtual pin,
//                env reads it and drives the actual DUT pin.
//
// RESET SEQUENCE IS DIFFERENT:
//   No start_item/finish_item, no sequencer communication.  It directly
//   manipulates DUT signals via config_db set of a virtual reset signal.
//   Once the DUT is in reset, the sequence waits N cycles, then releases.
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

  // Override: reset sequence doesn't generate transactions.
  // It drives and releases the async reset signal directly.
  virtual task body();
    logic aresetn;

    `uvm_info("reset_seq", $sformatf("Applying reset for %0d cycles...", reset_cycles), UVM_MEDIUM)

    // Get the reset signal handle from config_db.
    if (!uvm_config_db #(logic)::get(get_sequencer(), "", "aresetn_i", aresetn)) begin
      `uvm_warning("reset_seq", "aresetn_i not configured — using default signal drive path")
    end

    // Drive aresetn low for reset_cycles clock periods.
    // The actual signal driving happens via config_db set of a top-level
    // "aresetn" signal that interfaces subscribe to.
    uvm_config_db #(logic)::set(get_sequencer(), "", "aresetn_i", 1'b0);

    // Wait for the reset pulses to propagate.
    repeat (reset_cycles) @(posedge get_sequencer().m_sequencer_if.clk);

    // Release reset.
    uvm_config_db #(logic)::set(get_sequencer(), "", "aresetn_i", 1'b1);

    `uvm_info("reset_seq", "Reset released", UVM_MEDIUM)
  endtask

endclass : reset_seq