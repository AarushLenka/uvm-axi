//-------------------------------------------------------------------------
// File: axi_coverage.sv
// Description: Functional coverage subscriber for AXI4-Lite transactions.
//
// LEARNING GOALS:
//   - What uvm_subscriber is and how it differs from a scoreboard.
//   - How covergroups sample transaction-level behavior.
//   - What a cross coverpoint buys over separate coverpoints.
//
// WHAT IS uvm_subscriber?
//   A uvm_subscriber #(T) is a UVM component with a built-in analysis_export
//   and a write(T t) callback.  It is the natural shape for functional coverage:
//   connect it to the monitor stream, then sample each observed transaction.
//
// COVERAGE VS SCOREBOARD:
//   The scoreboard answers "was this behavior correct?".
//   Coverage answers "what behavior did we actually exercise?".
//   A passing scoreboard with poor coverage only proves a narrow scenario.
//
// WHY CROSS DIRECTION x RESPONSE?
//   Separate direction and response coverpoints can both reach 100% even if we
//   only saw WRITE+OKAY and READ+SLVERR.  The cross proves combinations were
//   exercised: WRITE+OKAY, READ+OKAY, WRITE+SLVERR, and READ+SLVERR.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_coverage extends uvm_subscriber #(axi_transaction);

  `uvm_component_utils(axi_coverage)

  bit [31:0] sample_addr;
  bit [1:0]  sample_resp;
  bit        sample_is_write;

  int unsigned num_samples;

  covergroup axi_cg;
    option.per_instance = 1;

    addr_cp: coverpoint sample_addr {
      bins reg_space     = {[32'h0000_0000:32'h0000_0FFF]};
      bins sram_space    = {[32'h0001_0000:32'h0001_0FFF]};
      bins illegal_low   = {[32'h0000_1000:32'h0000_FFFF]};
      bins illegal_high  = {[32'h0001_1000:32'hFFFF_FFFF]};
    }

    resp_cp: coverpoint sample_resp {
      bins okay   = {2'b00};
      bins slverr = {2'b10};
    }

    direction_cp: coverpoint sample_is_write {
      bins read  = {1'b0};
      bins write = {1'b1};
    }

    direction_resp_cross: cross direction_cp, resp_cp;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    axi_cg = new();
    num_samples = 0;
  endfunction

  virtual function void write(axi_transaction t);
    sample_addr     = t.addr;
    sample_resp     = t.resp;
    sample_is_write = t.is_write;
    num_samples++;
    axi_cg.sample();

    `uvm_info("axi_coverage",
              $sformatf("sample #%0d dir=%s addr=0x%h resp=%b coverage=%0.2f%%",
                        num_samples,
                        t.is_write ? "WRITE" : "READ",
                        t.addr,
                        t.resp,
                        axi_cg.get_inst_coverage()),
              UVM_MEDIUM)
  endfunction

  function real get_inst_coverage();
    return axi_cg.get_inst_coverage();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("axi_coverage",
              $sformatf("summary: samples=%0d coverage=%0.2f%%",
                        num_samples, axi_cg.get_inst_coverage()),
              UVM_LOW)
  endfunction

endclass : axi_coverage
