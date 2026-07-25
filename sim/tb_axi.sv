//-------------------------------------------------------------------------
// File: tb_axi.sv
// Description: Generic full AXI4-Lite UVM testbench top.
//
// HOW TO COMPILE:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -coverage all -f flist_axi.sv -l sim/logs/axi_smoke.log +UVM_TESTNAME=axi_smoke_test
//
// WHY THIS TOP IS GENERIC:
//   Step-specific tops were useful while building the environment.  From Step 7
//   onward, the module top should only own physical simulation objects: clock,
//   reset, interface, DUT, and the config_db virtual-interface set.  Test intent
//   lives in uvm/tests/axi_test_lib.sv and is selected by +UVM_TESTNAME.
//-------------------------------------------------------------------------

`timescale 1ns/1ps
`include "uvm_macros.svh"
import uvm_pkg::*;
import axi_pkg::*;

module tb_axi;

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
    uvm_config_db #(virtual axi_if)::set(uvm_root::get(), "*", "vif", tb_axi.axi_bus);
    run_test();
  end

endmodule : tb_axi
