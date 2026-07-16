//-------------------------------------------------------------------------
// File: tb_step2.sv
// Description: Step 2 UVM layer — env, test, and run_test bootstrap.
//              Companion to tb_step2_core.sv (physical layer).
//
// HOW TO COMPILE:
//   xrun -uvm -f flist_step2.sv
//
// HOW TO READ THIS FILE:
//   1. step2_env         — holds sequencer + driver, wires vif via config_db.
//   2. step2_smoke_test  — uvm_test that builds the env and starts the sequence.
//   3. initial block     — sets the vif handle in config_db, then calls run_test.
//
// THE CONFIG_DB CHAIN:
//   tb_step2.sv initial:   uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step2.axi_bus)
//         ↓
//   step2_env::build:      get -> set to "driver_h"
//         ↓
//   axi_driver::build:     get -> driver accesses vif.drv_cb.*
//
//   Using "virtual axi_if" (FULL interface, not just the clocking block)
//   lets us pass the complete handle.  The driver then uses vif.drv_cb
//   to access the clocking block signals.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;

//-------------------------------------------------------------------------
// step2_env — sequencer + driver.  No monitor/scoreboard yet (Steps 4/5).
//-------------------------------------------------------------------------
class step2_env extends uvm_env;

  `uvm_component_utils(step2_env)

  axi_sequencer sequencer_h;
  axi_driver    driver_h;

  // "virtual axi_if" — handle to the entire physical interface.
  // The driver accesses vif.drv_cb.signame through this handle.
  virtual axi_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    sequencer_h = axi_sequencer::type_id::create("sequencer_h", this);
    driver_h    = axi_driver::type_id::create("driver_h", this);

    // Retrieve the full interface handle from config_db.
    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("step2_env", "vif not found in config_db")
    end

    // Pass it down to the driver via its hierarchical path.
    uvm_config_db #(virtual axi_if)::set(this, "driver_h", "vif", vif);

    `uvm_info("step2_env", "build done", UVM_MEDIUM)
  endfunction

endclass : step2_env


//-------------------------------------------------------------------------
// step2_smoke_test — spawns one write transaction on the sequencer.
//-------------------------------------------------------------------------
class step2_smoke_test extends uvm_test;

  `uvm_component_utils(step2_smoke_test)

  step2_env env_h;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env_h = step2_env::type_id::create("env_h", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    `uvm_info("step2_test", "Tree built successfully", UVM_MEDIUM)
  endfunction

  task run_phase(uvm_phase phase);
    super.run_phase(phase);
    phase.raise_objection(this);

    `uvm_info("step2_smoke_test", "Starting single_write_seq", UVM_MEDIUM)

    fork
      begin
        single_write_seq seq = single_write_seq::type_id::create("seq");
        seq.write_addr = 32'h0000_0000;
        seq.write_data = 32'hDEAD_BEEF;
        seq.write_strb = 4'b1111;
        seq.wait_hint  = 0;
        seq.start(env_h.sequencer_h);
      end
    join_none

    // Wait 60 clock cycles (600 ns @ 100 MHz) — DUT takes ~170 ns with 0 wait states.
    repeat (60) @(posedge tb_step2.axi_bus.aclk);

    `uvm_info("step2_smoke_test", "Done - check SimVision for AW->W->B clean handshake", UVM_MEDIUM)
    phase.drop_objection(this);
  endtask

endclass : step2_smoke_test


//-------------------------------------------------------------------------
// Bootstrap — set the full interface handle before run_test() starts
// constructing UVM components in their build_phase callbacks.
//-------------------------------------------------------------------------
initial begin
  // Pass the full interface, not just a clocking block.
  uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step2.axi_bus);
  run_test();
end