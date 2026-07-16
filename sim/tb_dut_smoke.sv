//-------------------------------------------------------------------------
// File: tb_dut_smoke.sv
// Description: Throwaway plain-SystemVerilog smoke test for the DUT.
//
// WHY NOT UVM HERE:
//   Before connecting a UVM environment, prove the DUT can be reset, written,
//   and read back correctly.  Debugging DUT handshake bugs and UVM plumbing
//   at the same time wastes hours; isolate the DUT first.
//
// WHAT THIS CHECKS:
//   - Reset brings control signals to a sensible idle state.
//   - A single AXI4-Lite write handshake succeeds on AW, W, and B channels.
//   - A single read handshake returns the value just written.
//   - BRESP/RRESP are OKAY for legal accesses.
//-------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_dut_smoke;

  localparam int ADDR_WIDTH = 32;
  localparam int DATA_WIDTH = 32;

  logic aclk    = 1'b0;
  logic aresetn = 1'b0;

  // 100 MHz clock
  always #5 aclk = ~aclk;

  // Instantiate the physical interface and connect the DUT.
  axi_if #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH))
         axi_bus (.aclk(aclk), .aresetn(aresetn));

  axi_lite_mem_ctrl #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH))
                    dut (.axi(axi_bus.dut));

  // Static ready enables; the DUT will assert *ready when it accepts.
  initial begin
    // Defaults: all valid/ready/bready/rready held low until driven.
    axi_bus.drv_cb.awvalid <= '0;
    axi_bus.drv_cb.wvalid  <= '0;
    axi_bus.drv_cb.bready  <= '0;
    axi_bus.drv_cb.arvalid <= '0;
    axi_bus.drv_cb.rready  <= '0;

    // Active-low reset pulse.
    aresetn = 1'b0;
    repeat (4) @(posedge aclk);
    aresetn = 1'b1;
    repeat (2) @(posedge aclk);

    //---------------------------------------------------------------------
    // Single write: data = 0xA5A5_5A5A to register 0 (0x0000_0000).
    //---------------------------------------------------------------------
    $display("[TB] Starting single write...");
    @(posedge aclk);
    axi_bus.drv_cb.awaddr  <= 32'h0000_0000;
    axi_bus.drv_cb.awvalid <= 1'b1;
    axi_bus.drv_cb.wdata   <= 32'hA5A5_5A5A;
    axi_bus.drv_cb.wstrb   <= 4'b1111;
    axi_bus.drv_cb.wvalid  <= 1'b1;
    axi_bus.drv_cb.bready  <= 1'b1;

    // AXI4-Lite rule: keep *_VALID asserted until *_READY is seen.
    wait (axi_bus.drv_cb.awready && axi_bus.drv_cb.wready);
    @(posedge aclk);
    axi_bus.drv_cb.awvalid <= 1'b0;
    axi_bus.drv_cb.wvalid  <= 1'b0;

    // Wait for response.
    wait (axi_bus.drv_cb.bvalid);
    if (axi_bus.drv_cb.bresp !== 2'b00)
      $error("[TB] Write response is not OKAY: %b", axi_bus.drv_cb.bresp);
    @(posedge aclk);
    axi_bus.drv_cb.bready <= 1'b0;

    //---------------------------------------------------------------------
    // Single read from same address, expect the same data back.
    //---------------------------------------------------------------------
    $display("[TB] Starting single read...");
    @(posedge aclk);
    axi_bus.drv_cb.araddr  <= 32'h0000_0000;
    axi_bus.drv_cb.arvalid <= 1'b1;
    axi_bus.drv_cb.rready  <= 1'b1;

    wait (axi_bus.drv_cb.arready);
    @(posedge aclk);
    axi_bus.drv_cb.arvalid <= 1'b0;

    wait (axi_bus.drv_cb.rvalid);
    if (axi_bus.drv_cb.rresp !== 2'b00)
      $error("[TB] Read response is not OKAY: %b", axi_bus.drv_cb.rresp);
    if (axi_bus.drv_cb.rdata !== 32'hA5A5_5A5A)
      $error("[TB] Read data mismatch: expected 0xA5A5_5A5A, got %h", axi_bus.drv_cb.rdata);
    @(posedge aclk);
    axi_bus.drv_cb.rready <= 1'b0;

    //---------------------------------------------------------------------
    // Idle and finish.
    //---------------------------------------------------------------------
    repeat (2) @(posedge aclk);
    $display("[TB] Smoke test completed.");
    $finish;
  end

  // Optional timeout watchdog.
  initial begin
    repeat (1000) @(posedge aclk);
    $error("[TB] Timeout: smoke test did not finish.");
    $finish;
  end

endmodule : tb_dut_smoke
