//-------------------------------------------------------------------------
// File: tb_step5.sv
// Description: Step 5 testbench — real env + scoreboard.
//
// HOW TO COMPILE:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step5.sv -l sim/logs/tb_step5.log +UVM_TESTNAME=step5_scoreboard_smoke_test
//
// NEGATIVE CHECKER PROOF:
//   xrun -uvm -f flist_step5.sv -l sim/logs/tb_step5_negative.log +UVM_TESTNAME=step5_scoreboard_negative_test
//
// WHAT THIS CHECKS:
//   The Step 4 temporary printer is replaced by axi_scoreboard.  The scoreboard
//   receives monitor transactions and maintains an independent shadow-memory
//   model.  The smoke test should have zero mismatches.  The negative test
//   intentionally corrupts the DUT backdoor after a bus write, then reads the
//   same address through AXI so the scoreboard must report a mismatch.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;
import axi_pkg::*;

//-------------------------------------------------------------------------
// step5_base_test — common env construction and reset wait helper.
//-------------------------------------------------------------------------
class step5_base_test extends uvm_test;

  `uvm_component_utils(step5_base_test)

  axi_env env_h;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env_h = axi_env::type_id::create("env_h", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    `uvm_info("step5_test", "Tree built successfully with axi_env and scoreboard", UVM_MEDIUM)
  endfunction

  task wait_for_reset_release();
    wait (tb_step5.axi_bus.aresetn === 1'b1);
    repeat (2) @(posedge tb_step5.axi_bus.aclk);
  endtask

endclass : step5_base_test


//-------------------------------------------------------------------------
// step5_scoreboard_smoke_test — write/read should match with zero mismatches.
//-------------------------------------------------------------------------
class step5_scoreboard_smoke_test extends step5_base_test;

  `uvm_component_utils(step5_scoreboard_smoke_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    single_write_read_seq seq;
    bit                   seq_done;

    super.run_phase(phase);
    phase.raise_objection(this);

    wait_for_reset_release();

    seq_done = 1'b0;
    seq = single_write_read_seq::type_id::create("seq");
    seq.write_addr = 32'h0000_0008;
    seq.write_data = 32'h89AB_CDEF;
    seq.write_strb = 4'b1111;
    seq.wait_hint  = 0;

    `uvm_info("step5_scoreboard_smoke_test", "Starting scoreboard smoke sequence", UVM_MEDIUM)

    fork
      begin
        seq.start(env_h.agent_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        repeat (180) @(posedge tb_step5.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step5_scoreboard_smoke_test", "single_write_read_seq timed out before completion")
    end

    if (env_h.scoreboard_h.num_writes != 1 ||
        env_h.scoreboard_h.num_reads != 1 ||
        env_h.scoreboard_h.num_mismatches != 0) begin
      `uvm_error("step5_scoreboard_smoke_test",
                 $sformatf("Unexpected scoreboard summary writes=%0d reads=%0d mismatches=%0d",
                           env_h.scoreboard_h.num_writes,
                           env_h.scoreboard_h.num_reads,
                           env_h.scoreboard_h.num_mismatches))
    end

    `uvm_info("step5_scoreboard_smoke_test", "Done - scoreboard should report zero mismatches", UVM_MEDIUM)
    phase.drop_objection(this);
  endtask

endclass : step5_scoreboard_smoke_test


//-------------------------------------------------------------------------
// step5_scoreboard_negative_test — prove the scoreboard catches bad DUT data.
//-------------------------------------------------------------------------
class step5_scoreboard_negative_test extends step5_base_test;

  `uvm_component_utils(step5_scoreboard_negative_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    single_write_seq wr_seq;
    single_read_seq  rd_seq;
    bit              wr_done;
    bit              rd_done;

    super.run_phase(phase);
    phase.raise_objection(this);

    wait_for_reset_release();

    wr_done = 1'b0;
    wr_seq = single_write_seq::type_id::create("wr_seq");
    wr_seq.write_addr = 32'h0000_0008;
    wr_seq.write_data = 32'h1111_2222;
    wr_seq.write_strb = 4'b1111;
    wr_seq.wait_hint  = 0;

    `uvm_info("step5_scoreboard_negative_test", "Starting write before backdoor corruption", UVM_MEDIUM)

    fork
      begin
        wr_seq.start(env_h.agent_h.sequencer_h);
        wr_done = 1'b1;
      end
      begin
        repeat (120) @(posedge tb_step5.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!wr_done) begin
      `uvm_error("step5_scoreboard_negative_test", "single_write_seq timed out before completion")
      phase.drop_objection(this);
      return;
    end

    // The scoreboard learned 0x11112222 from the legal bus write above.  This
    // backdoor poke changes only the DUT state, not the scoreboard model.  The
    // following legal bus read should therefore produce a scoreboard mismatch.
    tb_step5.dut.reg_file[2] = 32'h3333_4444;
    `uvm_info("step5_scoreboard_negative_test", "Backdoor-corrupted dut.reg_file[2] to 0x33334444", UVM_MEDIUM)

    rd_done = 1'b0;
    rd_seq = single_read_seq::type_id::create("rd_seq");
    rd_seq.read_addr = 32'h0000_0008;
    rd_seq.wait_hint = 0;

    fork
      begin
        rd_seq.start(env_h.agent_h.sequencer_h);
        rd_done = 1'b1;
      end
      begin
        repeat (120) @(posedge tb_step5.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!rd_done) begin
      `uvm_error("step5_scoreboard_negative_test", "single_read_seq timed out before completion")
    end

    if (env_h.scoreboard_h.num_mismatches != 1) begin
      `uvm_error("step5_scoreboard_negative_test",
                 $sformatf("Expected exactly 1 scoreboard mismatch, got %0d",
                           env_h.scoreboard_h.num_mismatches))
    end
    else begin
      `uvm_info("step5_scoreboard_negative_test", "Negative test proved scoreboard reports the corrupted read", UVM_MEDIUM)
    end

    phase.drop_objection(this);
  endtask

endclass : step5_scoreboard_negative_test


//-------------------------------------------------------------------------
// Top module: clock/reset/interface/DUT/bootstrap.
//-------------------------------------------------------------------------
module tb_step5;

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
    uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step5.axi_bus);
    run_test();
  end

endmodule : tb_step5
