//-------------------------------------------------------------------------
// File: axi_env.sv
// Description: Real AXI UVM environment: agent + scoreboard + coverage.
//
// LEARNING GOALS:
//   - What uvm_env is and how it becomes the reusable verification container.
//   - How analysis-port wiring moves monitor observations into checkers.
//
// WHAT IS uvm_env?
//   A UVM component that collects verification components for a block-level
//   testbench.  For this project the env owns one AXI agent and one scoreboard.
//   Later steps add coverage and register-model pieces here without changing
//   every test.
//
// ANALYSIS DATA FLOW:
//   axi_monitor.item_ap -> axi_agent.item_ap -> axi_scoreboard.item_imp.
//   The monitor broadcasts completed observed transactions.  The scoreboard's
//   analysis_imp and coverage subscriber's analysis_export both receive the
//   same stream.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_env extends uvm_env;

  `uvm_component_utils(axi_env)

  axi_agent      agent_h;
  axi_scoreboard scoreboard_h;
  axi_coverage   coverage_h;

  virtual axi_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    agent_h      = axi_agent::type_id::create("agent_h", this);
    scoreboard_h = axi_scoreboard::type_id::create("scoreboard_h", this);
    coverage_h   = axi_coverage::type_id::create("coverage_h", this);

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("axi_env", "vif not found in config_db")
    end

    uvm_config_db #(virtual axi_if)::set(this, "agent_h", "vif", vif);
    uvm_config_db #(uvm_active_passive_enum)::set(this, "agent_h", "is_active", UVM_ACTIVE);

    `uvm_info("axi_env", "build done", UVM_MEDIUM)
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    agent_h.item_ap.connect(scoreboard_h.item_imp);
    agent_h.item_ap.connect(coverage_h.analysis_export);
    `uvm_info("axi_env", "connected agent analysis port to scoreboard and coverage", UVM_MEDIUM)
  endfunction

endclass : axi_env
