//-------------------------------------------------------------------------
// File: axi_agent.sv
// Description: AXI active/passive agent wrapper.
//
// LEARNING GOALS:
//   - What uvm_agent is and why drivers/sequencers/monitors live inside it.
//   - Active vs passive agents.
//   - How is_active is configured for later reuse.
//
// WHAT IS uvm_agent?
//   A UVM component that bundles all protocol-specific pieces for one bus
//   instance.  For AXI, the agent owns the sequencer, driver, and later the
//   monitor.  The env should not manually connect driver-to-sequencer forever;
//   that connection belongs to the protocol agent because it is AXI-specific.
//
// ACTIVE VS PASSIVE:
//   An ACTIVE agent drives traffic: it builds a sequencer and driver, then
//   connects driver.seq_item_port to sequencer.seq_item_export.
//   A PASSIVE agent only observes traffic: no sequencer, no driver, only a
//   monitor.  Passive mode is useful when this same verification IP watches an
//   AXI bus driven by some other master.  Step 3 has no monitor yet, but the
//   is_active hook is added now so the class has the shape of real reusable VIP.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_agent extends uvm_agent;

  `uvm_component_utils(axi_agent)

  axi_sequencer sequencer_h;
  axi_driver    driver_h;

  virtual axi_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    // uvm_agent already has an `is_active` member.  If nothing configures it,
    // default to UVM_ACTIVE for the Step 3 smoke test.
    if (!uvm_config_db #(uvm_active_passive_enum)::get(this, "", "is_active", is_active)) begin
      is_active = UVM_ACTIVE;
    end

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("axi_agent", "vif not found in config_db")
    end

    if (is_active == UVM_ACTIVE) begin
      sequencer_h = axi_sequencer::type_id::create("sequencer_h", this);
      driver_h    = axi_driver::type_id::create("driver_h", this);
      uvm_config_db #(virtual axi_if)::set(this, "driver_h", "vif", vif);
      `uvm_info("axi_agent", "built ACTIVE agent with sequencer and driver", UVM_MEDIUM)
    end
    else begin
      `uvm_info("axi_agent", "built PASSIVE agent placeholder (monitor arrives in Step 4)", UVM_MEDIUM)
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    if (is_active == UVM_ACTIVE) begin
      driver_h.seq_item_port.connect(sequencer_h.seq_item_export);
      `uvm_info("axi_agent", "connected driver seq_item_port to sequencer seq_item_export", UVM_MEDIUM)
    end
  endfunction

endclass : axi_agent
