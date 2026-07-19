//-------------------------------------------------------------------------
// File: single_write_seq.sv
// Description: Single AXI write transaction (no response check here — check
//              done by scoreboard in Step 5).  Write-path only for Step 2.
//
// LEARNING GOALS:
//   - start_item / finish_item pattern for sending one transaction.
//   - Why randomization happens BETWEEN start_item and finish_item.
//   - Inline constraints controlling the address range on a per-sequence basis.
//   - What happens when get_sequencer() is called in a non-hierarchical context.
//
// START_ITEM / FINISH_ITEM DETAIL:
//   start_item(tx)  — sequence requests sequencer, blocks until sequencer ready
//                     (get_next_item() context in driver frees the sequencer).
//                     Between start_item and finish_item, tx.randomize() runs.
//   finish_item(tx) — calls seq_item_port.put(tx), which unblocks the driver's
//                     get_next_item() call, passes tx to the driver, waits for
//                     item_done() before returning.  After this, tx has the
//                     resp field populated by the driver.
//
// THIS SEQUENCE IS WRITE-ONLY:
//   is_write is constrained to 1.  The read path (is_write=0) is added in Step 3.
//   The scoreboard comparison and response checking come in Step 5 — for Step 2
//   we just verify the driver drives the handshake and doesn't hang.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class single_write_seq extends uvm_sequence #(axi_transaction);

  `uvm_object_utils(single_write_seq)

  // Configurable fields — set via set_register_* before starting the sequence.
  rand logic [31:0]  write_addr;
  rand logic [31:0]  write_data;
  rand logic [3:0]   write_strb;
  int                wait_hint;

  constraint default_write_const {
    // REG space: 0x0000_0000 – 0x0000_0FFF
    write_addr inside { ['h0000_0000:'h0000_0FFF] };
    write_strb == 4'b1111;  // full-word write for single transactions
  }

  function new(string name = "single_write_seq");
    super.new(name);
    wait_hint = 0;
  endfunction

  virtual task body();
    axi_transaction tx;

    tx = axi_transaction::type_id::create("tx");
    if (!tx.randomize() with {
      is_write == 1'b1;
      addr    == local::write_addr;
      data    == local::write_data;
      strb    == local::write_strb;
      wait_state_hint == local::wait_hint;
    }) begin
      `uvm_error("single_write_seq", "randomize failed")
      return;
    end

    `uvm_info("single_write_seq", $sformatf("Starting write: addr=0x%h data=0x%h", tx.addr, tx.data), UVM_MEDIUM)

    `uvm_info("SEQ", "calling start_item (blocks on sequencer grant)", UVM_HIGH)
    start_item(tx);
    `uvm_info("SEQ", "start_item returned (grant OK) - calling finish_item (blocks on driver item_done)", UVM_HIGH)
    finish_item(tx);
    `uvm_info("SEQ", "finish_item returned (driver did item_done)", UVM_HIGH)

    `uvm_info("single_write_seq", $sformatf("Write done: resp=%b", tx.resp), UVM_MEDIUM)
  endtask

endclass : single_write_seq