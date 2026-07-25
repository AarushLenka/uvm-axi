//-------------------------------------------------------------------------
// File: axi_agent.sv
// Description: AXI active/passive agent wrapper.
//
// LEARNING GOALS:
//   - What uvm_agent is and why drivers/sequencers/monitors live inside it.
//   - Active vs passive agents.
//   - How is_active is configured for later reuse.
//   - How an agent republishes monitor observations through an analysis port.
//
// WHAT IS uvm_agent?
//   A UVM component that bundles all protocol-specific pieces for one bus
//   instance.  For AXI, the agent owns the sequencer, driver, and monitor.  The
//   env should not manually connect driver-to-sequencer forever; that
//   connection belongs to the protocol agent because it is AXI-specific.
//
// ACTIVE VS PASSIVE:
//   An ACTIVE agent drives traffic: it builds a sequencer and driver, then
//   connects driver.seq_item_port to sequencer.seq_item_export.
//   A PASSIVE agent only observes traffic: no sequencer, no driver, only a
//   monitor.  Passive mode is useful when this same verification IP watches an
//   AXI bus driven by some other master.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_agent extends uvm_agent;

  `uvm_component_utils(axi_agent)

  axi_sequencer sequencer_h;
  axi_driver    driver_h;
  axi_monitor   monitor_h;

  virtual axi_if vif;

  // The agent republishes the monitor's observed transactions.  Data flows:
  // monitor_h.item_ap -> agent.item_ap -> env subscribers (scoreboard,
  // coverage, temporary printers).  The agent stays the env's single AXI handle.
  uvm_analysis_port #(axi_transaction) item_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    item_ap = new("item_ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // uvm_agent already has an `is_active` member.  If nothing configures it,
    // default to UVM_ACTIVE for the smoke tests.
    if (!uvm_config_db #(uvm_active_passive_enum)::get(this, "", "is_active", is_active)) begin
      is_active = UVM_ACTIVE;
    end

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("axi_agent", "vif not found in config_db")
    end

    monitor_h = axi_monitor::type_id::create("monitor_h", this);
    uvm_config_db #(virtual axi_if)::set(this, "monitor_h", "vif", vif);

    if (is_active == UVM_ACTIVE) begin
      sequencer_h = axi_sequencer::type_id::create("sequencer_h", this);
      driver_h    = axi_driver::type_id::create("driver_h", this);
      uvm_config_db #(virtual axi_if)::set(this, "driver_h", "vif", vif);
      `uvm_info("axi_agent", "built ACTIVE agent with sequencer, driver, and monitor", UVM_MEDIUM)
    end
    else begin
      `uvm_info("axi_agent", "built PASSIVE agent with monitor only", UVM_MEDIUM)
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    if (is_active == UVM_ACTIVE) begin
      driver_h.seq_item_port.connect(sequencer_h.seq_item_export);
      `uvm_info("axi_agent", "connected driver seq_item_port to sequencer seq_item_export", UVM_MEDIUM)
    end

    monitor_h.item_ap.connect(item_ap);
    `uvm_info("axi_agent", "connected monitor item_ap to agent item_ap", UVM_MEDIUM)
  endfunction

endclass : axi_agent
