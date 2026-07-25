//-------------------------------------------------------------------------
// File: axi_test_lib.sv
// Description: Reusable AXI test library.
//
// LEARNING GOALS:
//   - What uvm_test is in a real test library, not a step-specific tb file.
//   - How tests instantiate the reusable env and start sequences.
//   - Why later tests should extend a common base test.
//
// WHAT IS uvm_test?
//   A uvm_test is the top UVM component selected by +UVM_TESTNAME.  It builds
//   the env, applies test-level configuration, raises/drops the run_phase
//   objection, and starts top-level sequences.  The module top owns physical
//   clock/reset/DUT wiring; the uvm_test owns verification intent.
//
// WHY A TEST LIBRARY?
//   Step 2-6 kept test classes in step-specific tb files while components were
//   still being built.  From Step 7 onward, tests live here and are selected by
//   name, while the top module stays generic.  That is the structure used by
//   real regressions: one top, many tests.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

//-------------------------------------------------------------------------
// axi_base_test — common env construction and reset wait helper.
//-------------------------------------------------------------------------
class axi_base_test extends uvm_test;

  `uvm_component_utils(axi_base_test)

  axi_env env_h;
  virtual axi_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    env_h = axi_env::type_id::create("env_h", this);

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("axi_base_test", "vif not found in config_db")
    end
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    `uvm_info("axi_base_test", "Tree built successfully with reusable axi_env", UVM_MEDIUM)
  endfunction

  task wait_for_reset_release();
    wait (vif.aresetn === 1'b1);
    repeat (2) @(posedge vif.aclk);
  endtask

  task run_write_read(string seq_name,
                      logic [31:0] addr,
                      logic [31:0] data,
                      int unsigned timeout_cycles = 220);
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
        repeat (timeout_cycles) @(posedge vif.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("axi_base_test",
                 $sformatf("%s timed out after %0d cycles",
                           seq_name, timeout_cycles))
    end
  endtask

endclass : axi_base_test


//-------------------------------------------------------------------------
// axi_smoke_test — first full env smoke test.
//-------------------------------------------------------------------------
class axi_smoke_test extends axi_base_test;

  `uvm_component_utils(axi_smoke_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    super.run_phase(phase);
    phase.raise_objection(this);

    wait_for_reset_release();

    `uvm_info("axi_smoke_test", "Starting full-env AXI smoke traffic", UVM_MEDIUM)

    run_write_read("reg_smoke_seq",  32'h0000_0008, 32'h0BAD_F00D);
    run_write_read("sram_smoke_seq", 32'h0001_0000, 32'hCAFE_1234);

    if (env_h.scoreboard_h.num_writes != 2 ||
        env_h.scoreboard_h.num_reads != 2 ||
        env_h.scoreboard_h.num_mismatches != 0) begin
      `uvm_error("axi_smoke_test",
                 $sformatf("Unexpected scoreboard summary writes=%0d reads=%0d mismatches=%0d",
                           env_h.scoreboard_h.num_writes,
                           env_h.scoreboard_h.num_reads,
                           env_h.scoreboard_h.num_mismatches))
    end

    if (env_h.coverage_h.num_samples != 4) begin
      `uvm_error("axi_smoke_test",
                 $sformatf("Expected 4 coverage samples, got %0d",
                           env_h.coverage_h.num_samples))
    end

    `uvm_info("axi_smoke_test",
              $sformatf("Done - scoreboard clean, coverage samples=%0d coverage=%0.2f%%",
                        env_h.coverage_h.num_samples,
                        env_h.coverage_h.get_inst_coverage()),
              UVM_MEDIUM)

    phase.drop_objection(this);
  endtask

endclass : axi_smoke_test
