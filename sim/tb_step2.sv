//-------------------------------------------------------------------------
// File: tb_step2.sv
// Description: Step 2 testbench — physical layer + UVM layer in one file.
//
// WHY ONE FILE, NOT TWO:
//   UVM testbenches are conventionally one compilation unit: classes at $unit
//   scope (above any module), then a single top module that owns the clock,
//   reset, interface, DUT, and the bootstrap `initial` that calls run_test().
//   Splitting the bootstrap `initial begin` into its own file made it sit at
//   file scope (outside any module) — illegal in SV, and it desyncs the parser.
//   Keeping it all here means classes are visible to the module (same unit) and
//   the `initial` is legally inside a module.
//
// HOW TO COMPILE (clean worklib first):
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step2.sv -l sim/logs/tb_step2.log +UVM_TESTNAME=step2_smoke_test
//
// THE CONFIG_DB CHAIN:
//   module tb_step2 initial:  set(uvm_root::get(), "*", "vif", tb_step2.axi_bus)
//         |
//   step2_env::build:         get -> set to "driver_h"
//         |
//   axi_driver::build:         get -> driver uses vif.drv_cb.*
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;
import axi_pkg::*;

// step2_env and step2_smoke_test live here at $unit scope.  They reference
// axi_sequencer / axi_driver / single_write_seq, all members of axi_pkg, made
// visible by the import above.

//-------------------------------------------------------------------------
// step2_env — minimal container: sequencer + driver.  No monitor/scoreboard.
//-------------------------------------------------------------------------
class step2_env extends uvm_env;

  `uvm_component_utils(step2_env)

  axi_sequencer sequencer_h;
  axi_driver    driver_h;

  virtual axi_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sequencer_h = axi_sequencer::type_id::create("sequencer_h", this);
    driver_h    = axi_driver::type_id::create("driver_h", this);

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("step2_env", "vif not found in config_db")
    end
    uvm_config_db #(virtual axi_if)::set(this, "driver_h", "vif", vif);
    `uvm_info("step2_env", "build done", UVM_MEDIUM)
  endfunction

  //-----------------------------------------------------------------------
  // connect_phase: wire driver's seq_item_port to sequencer's seq_item_export.
  //
  // WHY THIS IS MISSING AND WHY IT MATTERS:
  //   UVM TLM ports and exports are decoupled — a component has a port (put/get)
  //   but nothing is connected until connect_phase runs.  The driver calls
  //   seq_item_port.get_next_item(), which reads from the sequencer's
  //   seq_item_export.  If they are not connected, m_if is NULL and the first
  //   get_next_item() dereferences a null pointer (crash).
  //
  //   Normally the uvm_agent does this in its connect_phase:
  //     driver.seq_item_port.connect(sequencer.seq_item_export);
  //   Since we are not using an agent in Step 2, the env does it here.
  //
  //   connect_phase runs AFTER build_phase — children exist and have handles.
  //-----------------------------------------------------------------------
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    driver_h.seq_item_port.connect(sequencer_h.seq_item_export);
    `uvm_info("step2_env", "connect_phase done - seq_item_port wired to sequencer", UVM_MEDIUM)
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
    single_write_seq seq;
    bit              seq_done;

    super.run_phase(phase);
    phase.raise_objection(this);

    // Do not start protocol traffic during reset.  READY may be high while the
    // DUT flops are held in reset, but that is not a meaningful AXI transfer:
    // the DUT will ignore the beat and no B response will ever be generated.
    wait (tb_step2.axi_bus.aresetn === 1'b1);
    repeat (2) @(posedge tb_step2.axi_bus.aclk);

    `uvm_info("step2_smoke_test", "Starting single_write_seq", UVM_MEDIUM)

    seq_done = 1'b0;
    seq = single_write_seq::type_id::create("seq");
    seq.write_addr = 32'h0000_0000;
    seq.write_data = 32'hDEAD_BEEF;
    seq.write_strb = 4'b1111;
    seq.wait_hint  = 0;

    fork
      begin
        seq.start(env_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        // Timeout is intentionally tied to sequence completion, not just wall
        // time.  A fixed delay can hide a stuck driver: the test drops its
        // objection while finish_item() is still blocked waiting for item_done().
        repeat (100) @(posedge tb_step2.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step2_smoke_test", "single_write_seq timed out before driver item_done; check AW/W/B handshake")
    end

    `uvm_info("step2_smoke_test", "Done - check SimVision for clean AW/W/B handshake", UVM_MEDIUM)
    phase.drop_objection(this);
  endtask

endclass : step2_smoke_test


//-------------------------------------------------------------------------
// Top module: physical layer + bootstrap.  Classes above are visible here.
//-------------------------------------------------------------------------
module tb_step2;

  // 100 MHz clock.  MUST initialize aclk to 0: an uninit `logic` is X, and
  // `~X == X`, so the clock would never produce a real 0->1 edge.  Every
  // @(posedge aclk) in the design, clocking blocks, and driver would then
  // hang forever and the whole sim deadlocks at t=0.  This was the real root
  // cause of the Step 2 "hang after Starting write" - not the sequencer or
  // driver (those were also fixed, but the clock masked whether they worked).
  logic aclk = 1'b0;
  initial forever #5 aclk = ~aclk;

  // Active-low reset: assert at t=0, release after 8 cycles.
  logic aresetn;
  initial begin
    aresetn = 1'b0;
    repeat (8) @(posedge aclk);
    aresetn = 1'b1;
  end

  // AXI physical interface.
  axi_if #(.ADDR_WIDTH(32), .DATA_WIDTH(32))
         axi_bus (.aclk(aclk), .aresetn(aresetn));

  // DUT.
  axi_lite_mem_ctrl #(.ADDR_WIDTH(32), .DATA_WIDTH(32))
                    dut (.axi(axi_bus.dut));

  // Bootstrap: set vif in config_db BEFORE run_test() constructs the tree.
  initial begin
    uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step2.axi_bus);
    run_test();
  end

endmodule : tb_step2
