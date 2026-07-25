//-------------------------------------------------------------------------
// File: axi_lite_mem_ctrl.sv
// Description: AXI4-Lite memory-mapped register + SRAM controller DUT.
//
// LEARNING GOALS:
//   - Address decode into two spaces: register bank and SRAM.
//   - Generate AXI SLVERR for out-of-range or unmapped accesses.
//   - Programmable wait states via a control register, exercised by the UVM
//     testbench's wait_state_hint field later.
//   - Enforce AXI4-Lite handshake rules: *_VALID must stay high until the
//     corresponding *_READY handshake completes, and responses are held
//     until accepted.
//
// ADDRESS MAP (ADDR_WIDTH = 32):
//   0x0000_0000 - 0x0000_0FFF : register bank (4 KB, 32 x 32-bit regs)
//   0x0001_0000 - 0x0001_0FFF : SRAM        (4 KB, 256 x 32-bit words)
//   all other addresses       : SLVERR
//
// TIMESTAMP: `timescale first so this module has a time unit.  Xcelium aborts
// elaboration (CUMSTS) when modules without a timescale are mixed with ones
// that have it.
//-------------------------------------------------------------------------
`timescale 1ns/1ps

module axi_lite_mem_ctrl
#(
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 32
)(
  axi_if.dut  axi
);

  localparam int STRB_WIDTH = DATA_WIDTH / 8;

  // Address-space boundaries (upper 20 bits are the “region selector”).
  localparam logic [ADDR_WIDTH-1:0] REG_BASE  = 32'h0000_0000;
  localparam logic [ADDR_WIDTH-1:0] REG_MASK  = 32'hFFFF_F000; // 4 KB
  localparam logic [ADDR_WIDTH-1:0] SRAM_BASE = 32'h0001_0000;
  localparam logic [ADDR_WIDTH-1:0] SRAM_MASK = 32'hFFFF_F000; // 4 KB

  // SRAM is word-indexed by addr[11:2].
  localparam int SRAM_WORDS = 1024 / (DATA_WIDTH/8);

  // Memory arrays
  logic [DATA_WIDTH-1:0] reg_file [0:31];
  logic [DATA_WIDTH-1:0] sram     [0:SRAM_WORDS-1];

  // Write-transaction capture and state
  logic [ADDR_WIDTH-1:0] awaddr_captured;
  logic                  awaddr_valid;
  logic [DATA_WIDTH-1:0] wdata_captured;
  logic [STRB_WIDTH-1:0] wstrb_captured;
  logic                  wdata_valid;
  logic [1:0]            write_resp;
  logic                  write_active;
  logic                  bvalid_reg;
  logic [7:0]            write_wait;

  // Read-transaction capture and state
  logic [ADDR_WIDTH-1:0] araddr_captured;
  logic [DATA_WIDTH-1:0] read_data;
  logic [1:0]            read_resp;
  logic                  read_active;
  logic                  rvalid_reg;
  logic [7:0]            read_wait;

  // Reset-qualifier for cfg_wait_states.  On the clock edge immediately after
  // reset releases the foreach reg_file NBA may not have settled yet, so
  // cfg_wait_states could read as X and make bvalid_reg become X, causing the
  // response phase to stall indefinitely.  Qualifying with the flop's delayed
  // aresetn forces cfg_wait_states to 0 during the unsettled window.
  logic aresetn_q;
  always_ff @(posedge axi.aclk) aresetn_q <= axi.aresetn;

  // Wait-state source: register 1 bits [7:0].  Defaults to 0 after reset.
  wire [7:0] cfg_wait_states = aresetn_q ? reg_file[1][7:0] : 8'd0;

  //-----------------------------------------------------------------------
  // Helper: perform a write decode and return the AXI response.
  //   WSTRB is a byte-wise write-enable: only lanes with strobe asserted
  //   are updated.  Unwritten bytes in a register or SRAM word keep their
  //   previous value.
  //-----------------------------------------------------------------------
  function automatic void decode_write(
    input  logic [ADDR_WIDTH-1:0] addr,
    input  logic [DATA_WIDTH-1:0] data,
    input  logic [STRB_WIDTH-1:0] strb,
    output logic [1:0]            resp
  );
    logic [ADDR_WIDTH-1:0] region = addr & REG_MASK;
    if (region == REG_BASE) begin
      for (int b = 0; b < STRB_WIDTH; b++) begin
        if (strb[b]) begin
          reg_file[addr[6:2]][(8*b)+7 -: 8] = data[(8*b)+7 -: 8];
        end
      end
      resp = 2'b00; // OKAY
    end
    else if ((addr & SRAM_MASK) == SRAM_BASE) begin
      for (int b = 0; b < STRB_WIDTH; b++) begin
        if (strb[b]) begin
          sram[addr[11:2]][(8*b)+7 -: 8] = data[(8*b)+7 -: 8];
        end
      end
      resp = 2'b00;
    end
    else begin
      resp = 2'b10; // SLVERR
    end
  endfunction

  //-----------------------------------------------------------------------
  // Helper: perform a read decode and return data + response.
  //   This DUT returns zero data for illegal addresses and asserts SLVERR.
  //-----------------------------------------------------------------------
  function automatic void decode_read(
    input  logic [ADDR_WIDTH-1:0] addr,
    output logic [DATA_WIDTH-1:0] data,
    output logic [1:0]            resp
  );
    logic [ADDR_WIDTH-1:0] region = addr & REG_MASK;
    if (region == REG_BASE) begin
      data = reg_file[addr[6:2]];
      resp = 2'b00;
    end
    else if ((addr & SRAM_MASK) == SRAM_BASE) begin
      data = sram[addr[11:2]];
      resp = 2'b00;
    end
    else begin
      data = '0;
      resp = 2'b10;
    end
  endfunction

  //-----------------------------------------------------------------------
  // Main sequential logic: active-low asynchronous reset, synchronous state.
  //   We are explicitly *not* using UVM constructs in this module; the DUT
  //   must compile and simulate alone before any UVM testbench is attached.
  //-----------------------------------------------------------------------
  always_ff @(negedge axi.aresetn or posedge axi.aclk) begin
    if (!axi.aresetn) begin
      awaddr_captured <= '0;
      awaddr_valid    <= 1'b0;
      wdata_captured  <= '0;
      wstrb_captured  <= '0;
      wdata_valid     <= 1'b0;
      write_resp      <= 2'b00;
      write_active    <= 1'b0;
      bvalid_reg      <= 1'b0;
      write_wait      <= 8'd0;

      araddr_captured <= '0;
      read_data       <= '0;
      read_resp       <= 2'b00;
      read_active     <= 1'b0;
      rvalid_reg      <= 1'b0;
      read_wait       <= 8'd0;

      foreach (reg_file[i]) reg_file[i] <= '0;
      foreach (sram[i])     sram[i]     <= '0;
    end
    else begin
      //-------------------------------------------------------------------
      // WRITE PATH
      // AXI4-Lite permits the AW and W channels to complete in either order.
      // Capture each phase independently into sticky flags that are cleared
      // ONLY when the write commits - NOT every cycle.  Earlier code
      // defaulted `awaddr_valid <= 0` / `wdata_valid <= 0` each cycle, which
      // destroyed a just-captured address phase on the very next cycle if W
      // had not yet arrived, so AW-before-W (a legal AXI ordering) never
      // committed and BVALID never asserted.  Only the concurrent AW+W
      // smoke pattern worked, which masked the bug.
      //-------------------------------------------------------------------
      if (!write_active) begin
        // Set (do NOT default-clear) the capture flags on each handshake.
        if (axi.awvalid && axi.awready) begin
          awaddr_captured <= axi.awaddr;
          awaddr_valid    <= 1'b1;
        end

        if (axi.wvalid && axi.wready) begin
          wdata_captured <= axi.wdata;
          wstrb_captured <= axi.wstrb;
          wdata_valid    <= 1'b1;
        end

        // Commit only when BOTH phases are captured (either order).  Bits are
        // cleared HERE, on commit - never defaulted low each cycle.
        if (awaddr_valid && wdata_valid) begin
          decode_write(awaddr_captured, wdata_captured, wstrb_captured, write_resp);
          write_wait   <= cfg_wait_states;
          write_active <= 1'b1;
          bvalid_reg   <= (cfg_wait_states == 8'd0);
          awaddr_valid <= 1'b0;
          wdata_valid  <= 1'b0;
        end
      end
      else begin
        // Response phase.  Keep BVALID high and only accept the handshake
        // when the driver asserts BREADY on a cycle where BVALID is active.
        // AXI4-Lite rule: valid stays asserted until ready.
        if (!bvalid_reg && (write_wait != 8'd0)) begin
          write_wait <= write_wait - 8'd1;
          if (write_wait == 8'd1) begin
            bvalid_reg <= 1'b1;
          end
        end
        else if (bvalid_reg && axi.bready) begin
          bvalid_reg   <= 1'b0;
          write_active <= 1'b0;
        end
      end

      //-------------------------------------------------------------------
      // READ PATH
      // Single AR handshake, then delayed R response preloaded with decoded
      // data once the wait counter expires.
      //-------------------------------------------------------------------
      if (!read_active) begin
        if (axi.arvalid && axi.arready) begin
          araddr_captured <= axi.araddr;
          read_wait       <= cfg_wait_states;
          read_active     <= 1'b1;
          if (cfg_wait_states == 8'd0) begin
            decode_read(araddr_captured, read_data, read_resp);
            rvalid_reg <= 1'b1;
          end
        end
      end
      else begin
        if (!rvalid_reg && (read_wait != 8'd0)) begin
          read_wait <= read_wait - 8'd1;
          if (read_wait == 8'd1) begin
            decode_read(araddr_captured, read_data, read_resp);
            rvalid_reg <= 1'b1;
          end
        end
        else if (rvalid_reg && axi.rready) begin
          rvalid_reg  <= 1'b0;
          read_active <= 1'b0;
        end
      end
    end
  end

  //------------------------------------------------------------------------
  // Combinational ready/valid/response drivers.
  //   The DUT owns *READY (inputs to driver) and *VALID/*RESP (outputs to
  //   driver).  Holding BVALID/RVALID in registered form guarantees they stay
  //   high until the handshake completes, even if internal state changes.
  //------------------------------------------------------------------------
  // During reset, do not advertise acceptance of AXI beats.  This prevents a
  // master/driver from seeing READY high while the sequential write-capture
  // flops are being held reset, which would create a "handshake" the DUT cannot
  // actually remember.
  assign axi.awready = axi.aresetn && !write_active && !awaddr_valid;
  assign axi.wready  = axi.aresetn && !write_active && !wdata_valid;

  assign axi.bvalid  = bvalid_reg;
  assign axi.bresp   = write_resp;

  assign axi.arready = axi.aresetn && !read_active;
  assign axi.rvalid  = rvalid_reg;
  assign axi.rdata   = read_data;
  assign axi.rresp   = read_resp;

endmodule : axi_lite_mem_ctrl
