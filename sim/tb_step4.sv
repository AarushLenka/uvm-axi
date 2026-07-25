//-------------------------------------------------------------------------
// File: tb_step4.sv
// Description: Step 4 testbench — monitor + temporary transaction printer.
//
// HOW TO COMPILE:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step4.sv -l sim/logs/tb_step4.log +UVM_TESTNAME=step4_monitor_smoke_test
//
// WHAT THIS CHECKS:
//   The driver still performs the Step 3 write-read sequence, but the monitor
//   now independently reconstructs the bus traffic from AW/W/B and AR/R
//   handshakes.  A throwaway subscriber prints the transactions it receives.
//   The real scoreboard replaces this printer in Step 5.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;
import axi_pkg::*;

//-------------------------------------------------------------------------
// step4_tx_printer — temporary subscriber used only for the monitor checkpoint.
//
// WHAT IS uvm_subscriber?
//   A UVM component with a built-in analysis_export.  When some upstream
//   analysis_port writes a transaction, UVM calls this component's write()
//   method.  It is ideal for scoreboards, coverage collectors, and quick debug
//   printers like this one.
//-------------------------------------------------------------------------
class step4_tx_printer extends uvm_subscriber #(axi_transaction);

  `uvm_component_utils(step4_tx_printer)

  int unsigned num_seen;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    num_seen = 0;
  endfunction

  virtual function void write(axi_transaction t);
    num_seen++;

    if (t.is_write) begin
      `uvm_info("step4_tx_printer",
                $sformatf("Subscriber saw WRITE #%0d addr=0x%h data=0x%h strb=0b%b resp=%b",
                          num_seen, t.addr, t.data, t.strb, t.resp),
                UVM_MEDIUM)
    end
    else begin
      `uvm_info("step4_tx_printer",
                $sformatf("Subscriber saw READ  #%0d addr=0x%h data=0x%h resp=%b",
                          num_seen, t.addr, t.data, t.resp),
                UVM_MEDIUM)
    end
  endfunction

endclass : step4_tx_printer


//-------------------------------------------------------------------------
// step4_env — active AXI agent plus temporary subscriber.
//-------------------------------------------------------------------------
class step4_env extends uvm_env;

  `uvm_component_utils(step4_env)

  axi_agent        agent_h;
  step4_tx_printer printer_h;
  virtual axi_if   vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    agent_h   = axi_agent::type_id::create("agent_h", this);
    printer_h = step4_tx_printer::type_id::create("printer_h", this);

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("step4_env", "vif not found in config_db")
    end

    uvm_config_db #(virtual axi_if)::set(this, "agent_h", "vif", vif);
    uvm_config_db #(uvm_active_passive_enum)::set(this, "agent_h", "is_active", UVM_ACTIVE);

    `uvm_info("step4_env", "build done", UVM_MEDIUM)
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    // Data flow: monitor_h.item_ap -> agent_h.item_ap -> printer_h.analysis_export.
    // The subscriber receives exactly what later scoreboard/coverage components
    // will receive, so this is a focused checkpoint for monitor reconstruction.
    agent_h.item_ap.connect(printer_h.analysis_export);
    `uvm_info("step4_env", "connected agent analysis port to temporary printer", UVM_MEDIUM)
  endfunction

endclass : step4_env


//-------------------------------------------------------------------------
// step4_monitor_smoke_test — write known data, read it back, monitor observes.
//-------------------------------------------------------------------------
class step4_monitor_smoke_test extends uvm_test;

  `uvm_component_utils(step4_monitor_smoke_test)

  step4_env env_h;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env_h = step4_env::type_id::create("env_h", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    `uvm_info("step4_test", "Tree built successfully with monitor and printer", UVM_MEDIUM)
  endfunction

  task run_phase(uvm_phase phase);
    single_write_read_seq seq;
    bit                   seq_done;

    super.run_phase(phase);
    phase.raise_objection(this);

    wait (tb_step4.axi_bus.aresetn === 1'b1);
    repeat (2) @(posedge tb_step4.axi_bus.aclk);

    seq_done = 1'b0;
    seq = single_write_read_seq::type_id::create("seq");
    // Avoid register 1 at address 0x4: its low byte programs cfg_wait_states.
    // Writing 0x1234_ABCD there would set 205 wait states and make this smoke
    // test timeout before the read response appears.
    seq.write_addr = 32'h0000_0008;
    seq.write_data = 32'h1234_ABCD;
    seq.write_strb = 4'b1111;
    seq.wait_hint  = 0;

    `uvm_info("step4_monitor_smoke_test", "Starting monitored single_write_read_seq", UVM_MEDIUM)

    fork
      begin
        seq.start(env_h.agent_h.sequencer_h);
        seq_done = 1'b1;
      end
      begin
        repeat (180) @(posedge tb_step4.axi_bus.aclk);
      end
    join_any
    disable fork;

    if (!seq_done) begin
      `uvm_error("step4_monitor_smoke_test", "single_write_read_seq timed out before completion")
    end

    if (env_h.printer_h.num_seen != 2) begin
      `uvm_error("step4_monitor_smoke_test",
                 $sformatf("Expected printer to see 2 transactions, saw %0d",
                           env_h.printer_h.num_seen))
    end

    `uvm_info("step4_monitor_smoke_test", "Done - monitor should have printed one WRITE and one READ", UVM_MEDIUM)
    phase.drop_objection(this);
  endtask

endclass : step4_monitor_smoke_test


//-------------------------------------------------------------------------
// Top module: clock/reset/interface/DUT/bootstrap.
//-------------------------------------------------------------------------
module tb_step4;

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
    uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_step4.axi_bus);
    run_test();
  end

endmodule : tb_step4
