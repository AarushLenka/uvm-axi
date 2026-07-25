//-------------------------------------------------------------------------
// File: tb_step6.sv
// Description: Step 6 testbench — functional coverage subscriber.
//
// HOW TO COMPILE:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -coverage all -f flist_step6.sv -l sim/logs/tb_step6.log +UVM_TESTNAME=step6_coverage_smoke_test
//
// WHY -coverage all:
//   Xcelium does not enable covergroup sampling by default.  Without a coverage
//   switch it prints COVNSM, accepts sample() calls, but reports 0.00% from
//   get_inst_coverage().  The coverage subscriber is still connected, but the
//   simulator is not recording the covergroup bins.
//
// WHAT THIS CHECKS:
//   The env now has scoreboard and coverage connected to the same monitor
//   stream.  This test drives legal register traffic, legal SRAM traffic, and
//   illegal read/write traffic so the coverage subscriber samples address
//   regions, response types, directions, and direction x response combinations.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;
import axi_pkg::*;

class step6_coverage_smoke_test extends uvm_test;

  `uvm_component_utils(step6_coverage_smoke_test)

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
    `uvm_info("step6_test", "Tree built successfully with scoreboard and coverage", UVM_MEDIUM)
  endfunction

  task wait_for_reset_release();
    wait (tb_step6.axi_bus.aresetn === 1'b1);
    repeat (2) @(posedge tb_step6.axi_bus.aclk);
  endtask

  task run_write_read(string seq_name,
                      logic [31:0] addr,
                      logic [31:0] data);
    single_write_read_seq seq;
    bit                   seq_done;

    seq_done = 1'b0;
    seq = single_write_read_seq::type_id::create(seq_name);
    seq.write_addr = addr;
    seq.write_data = data;
    seq.write_strb = 4'b1111;
    seq.wait_hint  = 0;

    fork
      begin
        seq.start(env_h.agent_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        repeat (220) @(posedge tb_step6.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step6_coverage_smoke_test",
                 $sformatf("%s timed out", seq_name))
    end
  endtask

  task run_write(string seq_name,
                 logic [31:0] addr,
                 logic [31:0] data);
    single_write_seq seq;
    bit              seq_done;

    seq_done = 1'b0;
    seq = single_write_seq::type_id::create(seq_name);
    seq.write_addr = addr;
    seq.write_data = data;
    seq.write_strb = 4'b1111;
    seq.wait_hint  = 0;

    fork
      begin
        seq.start(env_h.agent_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        repeat (120) @(posedge tb_step6.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step6_coverage_smoke_test",
                 $sformatf("%s timed out", seq_name))
    end
  endtask

  task run_read(string seq_name,
                logic [31:0] addr);
    single_read_seq seq;
    bit             seq_done;

    seq_done = 1'b0;
    seq = single_read_seq::type_id::create(seq_name);
    seq.read_addr = addr;
    seq.wait_hint = 0;

    fork
      begin
        seq.start(env_h.agent_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        repeat (120) @(posedge tb_step6.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step6_coverage_smoke_test",
                 $sformatf("%s timed out", seq_name))
    end
  endtask

  task run_phase(uvm_phase phase);
    super.run_phase(phase);
    phase.raise_objection(this);

    wait_for_reset_release();

    `uvm_info("step6_coverage_smoke_test", "Starting coverage smoke traffic", UVM_MEDIUM)

    run_write_read("reg_write_read_seq",  32'h0000_0008, 32'h1357_2468);
    run_write_read("sram_write_read_seq", 32'h0001_0000, 32'hA5A5_5A5A);
    run_write("illegal_write_seq",        32'h0002_0000, 32'hDEAD_BEEF);
    run_read("illegal_read_seq",          32'h0002_0000);

    if (env_h.scoreboard_h.num_writes != 3 ||
        env_h.scoreboard_h.num_reads != 3 ||
        env_h.scoreboard_h.num_mismatches != 0) begin
      `uvm_error("step6_coverage_smoke_test",
                 $sformatf("Unexpected scoreboard summary writes=%0d reads=%0d mismatches=%0d",
                           env_h.scoreboard_h.num_writes,
                           env_h.scoreboard_h.num_reads,
                           env_h.scoreboard_h.num_mismatches))
    end

    if (env_h.coverage_h.num_samples != 6) begin
      `uvm_error("step6_coverage_smoke_test",
                 $sformatf("Expected 6 coverage samples, got %0d",
                           env_h.coverage_h.num_samples))
    end

    `uvm_info("step6_coverage_smoke_test",
              $sformatf("Done - coverage=%0.2f%%",
                        env_h.coverage_h.get_inst_coverage()),
              UVM_MEDIUM)

    phase.drop_objection(this);
  endtask

endclass : step6_coverage_smoke_test


module tb_step6;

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
    uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step6.axi_bus);
    run_test();
  end

endmodule : tb_step6
