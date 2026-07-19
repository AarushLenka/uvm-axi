//-------------------------------------------------------------------------
// File: axi_sequencer.sv
// Description: UVM sequencer — mediates between sequence and driver.
//
// LEARNING GOALS:
//   - Why uvm_sequencer is almost all boilerplate.
//   - What get_next_item / item_done handshake does in the driver/sequencer.
//   - Why the sequencer is a uvm_component (has a parent, participates in
//     phase callbacks, lives in the component hierarchy) while the sequence
//     is a uvm_object (no parent, created dynamic, not in the hierarchy).
//
// WHAT IS uvm_sequencer?
//   A uvm_component that implements the TLM interface that sequences talk to.
//   A sequence calls `start_item(tx)` / `finish_item(tx)` on the sequencer, and
//   the sequencer routes it to the driver's `get_next_item()` / `item_done()`.
//   The sequencer itself has almost zero logic here because AXI4-Lite is
//   single-lane (no out-of-order, no outstanding transactions, no transaction
//   IDs).  Once you add those features in the full AXI4 case, the sequencer
//   grows lock/arbitration logic.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_sequencer extends uvm_sequencer #(axi_transaction);

  `uvm_component_utils(axi_sequencer)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // WHY NOT super.run_phase(phase)?
  //   uvm_sequencer::run_phase calls sequencer.run(), which fork-join's two
  //   child threads: one manages the default sequence (blocks on semaphore),
  //   one waits for sequences to start (blocks on m_sequencer_if).  Both children
  //   are designed to run indefinitely in a real agent with an active driver
  //   feeding items.  In a Step 2 smoke test the driver never calls
  //   try_next_item() / item_done(), so the sequencer's internal processes
  //   deadlock and the entire UVM phase tree hangs.
  //
  //   Fix: just keep the phase alive with a raise/drop objection.  The
  //   sequencer has no work of its own to do in Step 2 — the connection to
  //   the driver is already done in the env's connect_phase.
  //
  //   Real multi-agent testbenches call super.run_phase(phase) because their
  //   agents have a running default sequence that processes requests via
  //   item_done() events.  Here we are the sole sequencer with no default
  //   sequence, so we skip it.
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    `uvm_info("axi_sequencer", "run_phase active - holding objection", UVM_MEDIUM)
    // Block here keeping phase alive.  Dropping objection unblocks at phase end.
    phase.drop_objection(this);
  endtask

endclass : axi_sequencer