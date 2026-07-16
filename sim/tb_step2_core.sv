//-------------------------------------------------------------------------
// File: tb_step2_core.sv
// Description: Step 2 physical-layer testbench — clock, reset, DUT, and
//              AXI interface.  No UVM code here.
//
// WHAT GOES IN THIS FILE:
//   - Clock and reset generation.
//   - axi_if instantiation.
//   - DUT instantiation.
//   - Config_db setup of vif BEFORE run_test() in the companion file.
//
// SEPARATION PRINCIPLE:
//   Physical layer (this file) has no UVM imports, no uvm_test, no config_db
//   reads.  It just produces clock/reset/signals.  The companion _uvm.sv
//   file contains the UVM tree.  This mirroring is how you keep DUT/UVM
//   concerns isolated for faster simulation iteration.
//-------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_step2;

  // 100 MHz clock — sets timescale for all #5 delays.
  logic aclk;
  initial forever #5 aclk = ~aclk;

  // Active-low reset: assert on time-0, release after 8 cycles.
  // ARESETn feeds BOTH the axi_if and the DUT.
  logic aresetn;
  initial begin
    aresetn = 1'b0;
    repeat (8) @(posedge aclk);
    aresetn = 1'b1;
  end

  //-----------------------------------------------------------------------
  // AXI physical interface — wires the bus signals.
  //-----------------------------------------------------------------------
  axi_if #(.ADDR_WIDTH(32), .DATA_WIDTH(32))
         axi_bus (.aclk(aclk), .aresetn(aresetn));

  //-----------------------------------------------------------------------
  // DUT — memory-mapped register + SRAM controller.
  //       Connected to axi_if via the .dut modport.
  //-----------------------------------------------------------------------
  axi_lite_mem_ctrl #(.ADDR_WIDTH(32), .DATA_WIDTH(32))
                    dut (.axi(axi_bus.dut));

endmodule : tb_step2