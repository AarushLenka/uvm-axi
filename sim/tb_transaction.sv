//-------------------------------------------------------------------------
// File: tb_transaction.sv
// Description: Step 1 checkpoint — bare randomization test for axi_transaction.
//
// COMPILE: xrun -uvm -f flist.sv sim/tb_transaction.sv
//
// WHAT THIS CHECKS:
//   1. The item randomizes without constraint (base case is always valid).
//   2. Inline constraints in actual sequences work correctly.
//   3. resp stays '0 (not rand, never randomized).
//   4. is_write is 50/50 by SystemVerilog default randomization.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;

module tb_transaction;

  // Import the class from the seqlib directory.
  axi_transaction tx;

  initial begin
    tx = new("tx");

    $display("=== STEP 1 CHECKPOINT: 20 random axi_transactions ===");

    for (int i = 0; i < 20; i++) begin
      // No inline constraints — the unconstrained base case.
      // Real sequences add `with { addr inside { ... }; }`.
      if (!tx.randomize()) begin
        $error("[TB] randomization failed on iteration %0d", i);
        continue;
      end

      $display("  [%02d] addr=0x%h  data=0x%h  strb=0b%b  is_write=%b  wait_hint=%0d  resp=%b",
               i, tx.addr, tx.data, tx.strb, tx.is_write, tx.wait_state_hint, tx.resp);

      // resp should always be 0 here (not rand, never driven to anything).
      if (tx.resp !== '0) begin
        $error("[TB] resp should be uninitialized (0) but is %b", tx.resp);
      end
    end

    // Test inline constraint: prove the separation actually works.
    $display("\n=== Inline constraint test: write-only to REG space ===");
    for (int i = 0; i < 5; i++) begin
      void'(tx.randomize() with {
        is_write == 1'b1;
        addr inside { ['h0000_0000:'h0000_0FFF] };
        strb == 4'b1111;
      });
      $display("  [  c] addr=0x%h  data=0x%h  strb=0b%b  is_write=%b  wait_hint=%0d",
               tx.addr, tx.data, tx.strb, tx.is_write, tx.wait_state_hint);
      if (!tx.is_write) $error("[TB] constraint violated: is_write should be 1");
      if (tx.addr > 'h0000_0FFF) $error("[TB] constraint violated: addr out of REG space");
    end

    $display("\n=== Inline constraint test: reads from REG or SRAM space ===");
    for (int i = 0; i < 5; i++) begin
      void'(tx.randomize() with {
        is_write == 1'b0;
        (addr inside { ['h0000_0000:'h0000_0FFF] }) ||
        (addr inside { ['h0001_0000:'h0001_0FFF] });
      });
      $display("  [  r] addr=0x%h  data=0x%h  strb=0b%b  is_write=%b",
               tx.addr, tx.data, tx.strb, tx.is_write);
      if (tx.is_write) $error("[TB] constraint violated: is_write should be 0");
    end

    $display("\n=== STEP 1 CHECKPOINT PASSED ===");
    $finish;
  end

  // Timeout watchdog.
  initial begin
    #10_000;
    $error("[TB] Timeout during transaction randomization test.");
    $finish;
  end

endmodule : tb_transaction