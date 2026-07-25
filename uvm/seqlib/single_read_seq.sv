//-------------------------------------------------------------------------
// File: single_read_seq.sv
// Description: Single AXI read transaction.
//
// LEARNING GOALS:
//   - Reuse the same axi_transaction item for standalone reads.
//   - Keep stimulus generation separate from scoreboard checking.
//
// WHY THIS SEQUENCE EXISTS:
//   single_write_read_seq is convenient for the normal smoke path.  The Step 5
//   negative test needs finer control: write through the bus, corrupt the DUT
//   backdoor, then read through the bus so the scoreboard can catch the bad
//   returned data.  A standalone read sequence gives that control.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class single_read_seq extends uvm_sequence #(axi_transaction);

  `uvm_object_utils(single_read_seq)

  rand logic [31:0] read_addr;
  int               wait_hint;

  constraint default_read_const {
    read_addr inside { ['h0000_0000:'h0000_0FFF] };
  }

  function new(string name = "single_read_seq");
    super.new(name);
    wait_hint = 0;
  endfunction

  virtual task body();
    axi_transaction tx;

    tx = axi_transaction::type_id::create("tx");
    if (!tx.randomize() with {
      is_write == 1'b0;
      addr    == local::read_addr;
      strb    == 4'b0000;
      wait_state_hint == local::wait_hint;
    }) begin
      `uvm_error("single_read_seq", "randomize failed")
      return;
    end

    `uvm_info("single_read_seq",
              $sformatf("Starting read: addr=0x%h", tx.addr),
              UVM_MEDIUM)

    start_item(tx);
    finish_item(tx);

    `uvm_info("single_read_seq",
              $sformatf("Read done: data=0x%h resp=%b", tx.data, tx.resp),
              UVM_MEDIUM)
  endtask

endclass : single_read_seq
