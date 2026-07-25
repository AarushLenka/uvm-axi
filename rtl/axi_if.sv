//-------------------------------------------------------------------------
// File: axi_if.sv
// Description: AXI4-Lite physical interface with dual clocking blocks.
//
// WHY THIS FILE EXISTS FIRST:
//   The interface is the boundary between the testbench and the DUT.  Every
//   UVM agent ultimately wiggles signals declared here.  Getting the clocking
//   blocks right now prevents race-condition debugging later.
//
// AXI4-Lite channels (5 independent handshake channel pairs):
//   - AW : write address  (AWADDR, AWVALID, AWREADY)
//   - W  : write data    (WDATA, WSTRB, WVALID, WREADY)
//   - B  : write response (BRESP, BVALID, BREADY)
//   - AR : read address   (ARADDR, ARVALID, ARREADY)
//   - R  : read data      (RDATA, RRESP, RVALID, RREADY)
//
// SLVERR (2'b10) is the only non-OKAY response used in this project.
//
// TIMESTAMP: `timescale must precede every other construct in the file so the
// interface inherits a time unit.  Xcelium aborts elaboration (CUMSTS) if any
// module/interface in the design lacks a timescale while others have one.
//-------------------------------------------------------------------------
`timescale 1ns/1ps

`ifndef AXI_IF_SV
`define AXI_IF_SV

interface axi_if #(parameter int ADDR_WIDTH = 32,
                   parameter int DATA_WIDTH = 32)
                  (input logic aclk,
                   input logic aresetn);

  // AXI4-Lite has one address per channel, one data bus per channel.

  //-----------------------------------------------------------------------
  // WHAT IS A CLOCKING BLOCK?
  //   A clocking block bundles a group of signals with a common clock edge
  //   and explicit skews.  It is the SystemVerilog answer to "when, relative
  //   to the clock, do I drive or sample these signals?".
  //
  // WHY TWO SEPARATE BLOCKS (drv_cb vs mon_cb)?
  //   The driver writes through a clocking block so its assignments happen in
  //   a controlled clocking-block output region, not in the same active region
  //   as DUT flops.  With output #1, a value assigned after one clocking event
  //   is driven 1 ns after that event and is stable for the DUT at the next
  //   posedge.  The monitor samples through a separate block so it observes the
  //   stable bus values for a clock edge without racing driver/DUT updates.
  //
  // WHAT IS SKEW?
  //   "output #1" in a clocking block means the driver writes the signal 1 ns
  //   after the clocking event.  "input #1step" means the monitor samples the
  //   signal one scheduler time step before the clocking event, i.e. the value
  //   that was stable going into the edge.  This is exactly the value a flop
  //   would use for a synchronous handshake decision.
  //
  // WHAT BREAKS IF THIS IS WRONG?
  //   If the driver and DUT update/sample in the same scheduler region, you can
  //   get non-deterministic handshake failures that look like DUT bugs but are
  //   testbench race conditions.  If the monitor samples in a racy region, it
  //   may record values changed by the testbench after the edge instead of the
  //   values that formed the actual handshake at the edge.
  //-----------------------------------------------------------------------

  // Write address channel
  logic [ADDR_WIDTH-1:0] awaddr;
  logic                  awvalid;
  logic                  awready;

  // Write data channel
  logic [DATA_WIDTH-1:0] wdata;
  logic [DATA_WIDTH/8-1:0] wstrb;
  logic                  wvalid;
  logic                  wready;

  // Write response channel
  logic [1:0]            bresp;
  logic                  bvalid;
  logic                  bready;

  // Read address channel
  logic [ADDR_WIDTH-1:0] araddr;
  logic                  arvalid;
  logic                  arready;

  // Read data channel
  logic [DATA_WIDTH-1:0] rdata;
  logic [1:0]            rresp;
  logic                  rvalid;
  logic                  rready;

  //-----------------------------------------------------------------------
  // drv_cb : used by the UVM driver to drive stimulus into the DUT.
  //   Output skew is set to #1, so assignments made on a clocking event are
  //   driven 1 ns later and then remain stable for the next DUT sampling edge.
  //   Inputs like *READY are sampled by the clocking block so the driver can
  //   decide when a handshake completed.
  //-----------------------------------------------------------------------
  clocking drv_cb @(posedge aclk);
    output #1 awaddr;
    output #1 awvalid;
    input        awready;

    output #1 wdata;
    output #1 wstrb;
    output #1 wvalid;
    input        wready;

    input        bresp;
    input        bvalid;
    output #1 bready;

    output #1 araddr;
    output #1 arvalid;
    input        arready;

    input        rdata;
    input        rresp;
    input        rvalid;
    output #1 rready;
  endclocking

  //-----------------------------------------------------------------------
  // mon_cb : used by the UVM monitor to reconstruct transactions.
  //   #1step means sample the stable value immediately before the posedge.  For
  //   synchronous protocols, that is the value participating in the posedge
  //   handshake, without racing updates scheduled after the edge.
  //-----------------------------------------------------------------------
  clocking mon_cb @(posedge aclk);
    input #1step awaddr;
    input #1step awvalid;
    input #1step awready;

    input #1step wdata;
    input #1step wstrb;
    input #1step wvalid;
    input #1step wready;

    input #1step bresp;
    input #1step bvalid;
    input #1step bready;

    input #1step araddr;
    input #1step arvalid;
    input #1step arready;

    input #1step rdata;
    input #1step rresp;
    input #1step rvalid;
    input #1step rready;
  endclocking

  //-----------------------------------------------------------------------
  // modports enforce direction discipline at compile time.
  //   DRIVER uses drv_cb: it can only drive outputs and read inputs.
  //   MONITOR uses mon_cb: it can only sample inputs; never drives pins.
  //   DUT modport views the bus from the DUT's perspective (inputs become
  //   outputs and vice versa).
  //-----------------------------------------------------------------------
  modport driver  (clocking drv_cb, input aresetn);
  modport monitor (clocking mon_cb, input aresetn);
  modport dut     (input  aclk, aresetn,
                   output awaddr, awvalid, input awready,
                   output wdata,  wstrb, wvalid, input wready,
                   input  bresp, bvalid, output bready,
                   output araddr, arvalid, input arready,
                   input  rdata, rresp, rvalid, output rready);

endinterface : axi_if

`endif // AXI_IF_SV
