//-------------------------------------------------------------------------
// File: tb_step3.sv
// Description: Step 3 testbench — read path + active AXI agent wrapper.
//
// HOW TO COMPILE:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step3.sv -l sim/logs/tb_step3.log +UVM_TESTNAME=step3_smoke_test
//
// WHAT CHANGED FROM STEP 2:
//   The env no longer owns sequencer+driver directly.  It owns axi_agent, and
//   the agent owns/connects the sequencer and driver.  This is the normal UVM
//   hierarchy because the agent is the reusable AXI verification component.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;
import axi_pkg::*;

//-------------------------------------------------------------------------
// step3_env — minimal env with one active AXI agent.
//-------------------------------------------------------------------------
class step3_env extends uvm_env;

  `uvm_component_utils(step3_env)

  axi_agent agent_h;
  virtual axi_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    agent_h = axi_agent::type_id::create("agent_h", this);

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("step3_env", "vif not found in config_db")
    end

    uvm_config_db #(virtual axi_if)::set(this, "agent_h", "vif", vif);
    uvm_config_db #(uvm_active_passive_enum)::set(this, "agent_h", "is_active", UVM_ACTIVE);

    `uvm_info("step3_env", "build done", UVM_MEDIUM)
  endfunction

endclass : step3_env


//-------------------------------------------------------------------------
// step3_smoke_test — write known data, then read it back.
//-------------------------------------------------------------------------
class step3_smoke_test extends uvm_test;

  `uvm_component_utils(step3_smoke_test)

  step3_env env_h;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env_h = step3_env::type_id::create("env_h", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    `uvm_info("step3_test", "Tree built successfully with AXI agent", UVM_MEDIUM)
  endfunction

  task run_phase(uvm_phase phase);
    single_write_read_seq seq;
    bit                   seq_done;

    super.run_phase(phase);
    phase.raise_objection(this);

    wait (tb_step3.axi_bus.aresetn === 1'b1);
    repeat (2) @(posedge tb_step3.axi_bus.aclk);

    seq_done = 1'b0;
    seq = single_write_read_seq::type_id::create("seq");
    seq.write_addr = 32'h0000_0000;
    seq.write_data = 32'hCAFE_BABE;
    seq.write_strb = 4'b1111;
    seq.wait_hint  = 0;

    `uvm_info("step3_smoke_test", "Starting single_write_read_seq", UVM_MEDIUM)

    fork
      begin
        seq.start(env_h.agent_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        repeat (150) @(posedge tb_step3.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step3_smoke_test", "single_write_read_seq timed out before completion")
    end

    `uvm_info("step3_smoke_test", "Done - check AW/W/B then AR/R handshakes in SimVision", UVM_MEDIUM)
    phase.drop_objection(this);
  endtask

endclass : step3_smoke_test


//-------------------------------------------------------------------------
// Top module: clock/reset/interface/DUT/bootstrap.
//-------------------------------------------------------------------------
module tb_step3;

  logic aclk = 1'b0;
  initial forever #5 aclk = ~aclk;

  logic aresetn;
  initial begin
    aresetn = 1'b0;
    repeat (8) @(posedge aclk);
    aresetn = 1'b1;
  end

  axi_if #(.ADDR_WIDTH(32), .DATA_WIDTH(32))
         axi_bus (.aclk(aclk), .aresetn(aresetn));

  axi_lite_mem_ctrl #(.ADDR_WIDTH(32), .DATA_WIDTH(32))
                    dut (.axi(axi_bus.dut));

  initial begin
    uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step3.axi_bus);
    run_test();
  end

endmodule : tb_step3
