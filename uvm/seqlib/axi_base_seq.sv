//-------------------------------------------------------------------------
// File: axi_base_seq.sv
// Description: Base sequence — parent of all AXI test sequences.
//
// LEARNING GOALS:
//   - What uvm_sequence is vs uvm_sequence_item (object vs component).
//   - start_item / finish_item handshake with the sequencer.
//   - Why body() is virtual and requires a `super.body()` call.
//   - config_db access for retrieving sequencer-specific settings.
//
// WHAT IS uvm_sequence?
//   A uvm_object (NOT a component) that generates or controls sequence items.
//   Lives OUTSIDE the UVM component hierarchy — created on the heap, not
//   constructed via parent-child.  A test or higher-level sequence calls
//   `seq.start(sequencer)` to begin execution.
//
//   Key separation:
//     uvm_sequence_item — the THING to send (a descriptor object, rand fields)
//     uvm_sequence      — the LOGIC that creates/randomizes/sequences items
//
//   A sequence can be hierarchical:
//     virtual_sequence starts reset_seq, then register_seq, then stress_seq
//     without knowing how any of them actually drive pins (only their items).
//
// START_ITEM / FINISH_ITEM:
//   These are the TLM handoff calls.  start_item(tx) reserves the sequencer;
//   finish_item(tx) calls seq_item_port.put() which unblocks driver's
//   get_next_item(), delivers the item, then returns.  After this, tx has the
//   resp field populated by the driver.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_base_seq extends uvm_sequence #(axi_transaction);

  `uvm_object_utils(axi_base_seq)

  function new(string name = "axi_base_seq");
    super.new(name);
    // Objections are NOT auto-raised by sequences here.  The owning test
    // raises/drops the phase objection in its run_phase; a sequence started
    // under that objection stays alive until the sequence's body() returns.
    // (UVM 1.2 has no set_automatic_phase_objection; that was a fabricated
    //  name.  Manual objection at the test level is the simplest correct
    //  pattern and is what step2_smoke_test uses.)
  endfunction

  // body is virtual — derived sequences override this.
  // Calling super.body() is REQUIRED per UVM base-class contract.
  virtual task body();
    `uvm_info("axi_base_seq", "body started", UVM_MEDIUM)
    // Common setup for all sequences goes here (e.g. config_db access).
  endtask

endclass : axi_base_seq