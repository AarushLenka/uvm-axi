//-------------------------------------------------------------------------
// File: axi_sequencer.sv
// Description: UVM sequencer - mediates between sequence and driver.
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
//
// WHY NO run_phase OVERRIDE:
//   uvm_sequencer#(REQ,RSP) inherits a run_phase from uvm_sequencer_base that
//   runs the request/grant arbitration: it is what makes start_item() return
//   a grant and what lets get_next_item() on the driver side pull the item.
//   Overriding run_phase without calling super.run_phase (or replacing it with
//   a bare raise/drop objection) REMOVES that machinery - the sequence then
//   deadlocks in start_item waiting for a grant that never comes.  So we do
//   NOT override run_phase here; we inherit the base behavior intact.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_sequencer extends uvm_sequencer #(axi_transaction);

  `uvm_component_utils(axi_sequencer)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Intentionally no run_phase override: inherit uvm_sequencer_base::run_phase
  // so the grant/arbitration machinery runs and start_item() can complete.

endclass : axi_sequencer
