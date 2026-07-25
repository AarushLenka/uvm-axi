//-------------------------------------------------------------------------
// File: single_write_read_seq.sv
// Description: One AXI write followed by a read from the same address.
//
// LEARNING GOALS:
//   - Reuse one transaction type for both write and read commands.
//   - Show that response fields are written back by the driver before
//     finish_item() returns.
//   - Keep checking lightweight in Step 3; the scoreboard becomes the real
//     checker in Step 5.
//
// WHY THIS SEQUENCE EXISTS:
//   Step 2 proved the write channel plumbing.  Step 3 adds read-channel
//   plumbing, so the simplest meaningful stimulus is:
//     write known data -> read same address -> compare returned data locally.
//   This is not a replacement for a scoreboard.  It is a smoke test that tells
//   us the read driver path and DUT read path are basically connected.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class single_write_read_seq extends uvm_sequence #(axi_transaction);

  `uvm_object_utils(single_write_read_seq)

  rand logic [31:0] write_addr;
  rand logic [31:0] write_data;
  rand logic [3:0]  write_strb;
  int               wait_hint;

  constraint default_write_read_const {
    write_addr inside { ['h0000_0000:'h0000_0FFF] };
    write_strb == 4'b1111;
  }

  function new(string name = "single_write_read_seq");
    super.new(name);
    wait_hint = 0;
  endfunction

  virtual task body();
    axi_transaction wr_tx;
    axi_transaction rd_tx;

    wr_tx = axi_transaction::type_id::create("wr_tx");
    rd_tx = axi_transaction::type_id::create("rd_tx");

    if (!wr_tx.randomize() with {
      is_write == 1'b1;
      addr    == local::write_addr;
      data    == local::write_data;
      strb    == local::write_strb;
      wait_state_hint == local::wait_hint;
    }) begin
      `uvm_error("single_write_read_seq", "write randomize failed")
      return;
    end

    `uvm_info("single_write_read_seq",
              $sformatf("Starting write: addr=0x%h data=0x%h", wr_tx.addr, wr_tx.data),
              UVM_MEDIUM)
    start_item(wr_tx);
    finish_item(wr_tx);
    `uvm_info("single_write_read_seq",
              $sformatf("Write done: resp=%b", wr_tx.resp),
              UVM_MEDIUM)

    if (wr_tx.resp != 2'b00) begin
      `uvm_error("single_write_read_seq",
                 $sformatf("Expected OKAY write response, got %b", wr_tx.resp))
      return;
    end

    if (!rd_tx.randomize() with {
      is_write == 1'b0;
      addr    == local::write_addr;
      strb    == 4'b0000;
      wait_state_hint == local::wait_hint;
    }) begin
      `uvm_error("single_write_read_seq", "read randomize failed")
      return;
    end

    `uvm_info("single_write_read_seq",
              $sformatf("Starting read: addr=0x%h", rd_tx.addr),
              UVM_MEDIUM)
    start_item(rd_tx);
    finish_item(rd_tx);
    `uvm_info("single_write_read_seq",
              $sformatf("Read done: data=0x%h resp=%b", rd_tx.data, rd_tx.resp),
              UVM_MEDIUM)

    if (rd_tx.resp != 2'b00) begin
      `uvm_error("single_write_read_seq",
                 $sformatf("Expected OKAY read response, got %b", rd_tx.resp))
    end
    else if (rd_tx.data != write_data) begin
      `uvm_error("single_write_read_seq",
                 $sformatf("Readback mismatch: expected 0x%h got 0x%h",
                           write_data, rd_tx.data))
    end
    else begin
      `uvm_info("single_write_read_seq",
                $sformatf("Readback matched expected data 0x%h", rd_tx.data),
                UVM_MEDIUM)
    end
  endtask

endclass : single_write_read_seq
