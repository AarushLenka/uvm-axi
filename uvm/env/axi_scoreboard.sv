//-------------------------------------------------------------------------
// File: axi_scoreboard.sv
// Description: AXI4-Lite scoreboard with an independent shadow-memory model.
//
// LEARNING GOALS:
//   - What uvm_scoreboard is and why it receives monitor transactions.
//   - How uvm_analysis_imp connects a passive monitor stream into a checker.
//   - Why a reference model should be independent from the RTL implementation.
//   - How reads from never-written locations are handled.
//
// WHAT IS uvm_scoreboard?
//   A UVM component that checks observed DUT behavior against an expected model.
//   It does not drive pins and it does not ask sequences what they intended.
//   It receives completed transactions from the monitor and decides whether the
//   DUT response/data matches the protocol-level reference behavior.
//
// WHY A PLAIN ASSOCIATIVE ARRAY, NOT RTL AGAIN?
//   The scoreboard's shadow_mem is intentionally a simple associative array:
//     key = word-aligned address, value = expected 32-bit data.
//   We do NOT reimplement the DUT's state machines, captured-valid flags, or
//   wait counters.  A scoreboard should be an independent reference model.  If
//   the checker copies the RTL structure, it is easy to copy the same bug and
//   get a permanently green but useless testbench.
//
// READS FROM NEVER-WRITTEN LOCATIONS:
//   The DUT resets memories/registers to zero.  The reference model mirrors
//   that behavior by returning 0 for any legal address that is not present in
//   shadow_mem.  This corner case matters: without a defined default, an
//   unwritten read would compare against X and either hide bugs or create false
//   failures.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(axi_scoreboard)

  // uvm_analysis_imp is the receiving endpoint for an analysis connection.
  // Data flow: monitor.item_ap -> agent.item_ap -> env -> item_imp.write(tx).
  // Unlike analysis_port, an analysis_imp terminates the connection and calls
  // this scoreboard's write() method for every observed transaction.
  uvm_analysis_imp #(axi_transaction, axi_scoreboard) item_imp;

  bit [31:0] shadow_mem [bit [31:0]];

  int unsigned num_writes;
  int unsigned num_reads;
  int unsigned num_mismatches;

  localparam bit [31:0] REG_BASE  = 32'h0000_0000;
  localparam bit [31:0] REG_MASK  = 32'hFFFF_F000;
  localparam bit [31:0] SRAM_BASE = 32'h0001_0000;
  localparam bit [31:0] SRAM_MASK = 32'hFFFF_F000;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    item_imp = new("item_imp", this);
    num_writes = 0;
    num_reads = 0;
    num_mismatches = 0;
  endfunction

  virtual function void write(axi_transaction tx);
    if (tx.is_write) begin
      check_write(tx);
    end
    else begin
      check_read(tx);
    end
  endfunction

  function bit addr_is_legal(bit [31:0] addr);
    return (((addr & REG_MASK) == REG_BASE) ||
            ((addr & SRAM_MASK) == SRAM_BASE));
  endfunction

  function bit [31:0] word_addr(bit [31:0] addr);
    return {addr[31:2], 2'b00};
  endfunction

  function bit [31:0] apply_strb(bit [31:0] old_data,
                                 bit [31:0] new_data,
                                 bit [3:0]  strb);
    bit [31:0] merged;

    merged = old_data;
    for (int b = 0; b < 4; b++) begin
      if (strb[b]) begin
        merged[(8*b)+7 -: 8] = new_data[(8*b)+7 -: 8];
      end
    end

    return merged;
  endfunction

  function bit [31:0] expected_data(bit [31:0] addr);
    bit [31:0] key;

    key = word_addr(addr);
    if (shadow_mem.exists(key)) begin
      return shadow_mem[key];
    end

    return 32'h0000_0000;
  endfunction

  function void check_write(axi_transaction tx);
    bit [31:0] key;
    bit [31:0] old_data;
    bit [31:0] new_data;

    num_writes++;

    if (!addr_is_legal(tx.addr)) begin
      if (tx.resp != 2'b10) begin
        num_mismatches++;
        `uvm_error("axi_scoreboard",
                   $sformatf("Illegal WRITE addr=0x%h expected SLVERR got resp=%b",
                             tx.addr, tx.resp))
      end
      return;
    end

    if (tx.resp != 2'b00) begin
      num_mismatches++;
      `uvm_error("axi_scoreboard",
                 $sformatf("Legal WRITE addr=0x%h expected OKAY got resp=%b",
                           tx.addr, tx.resp))
      return;
    end

    key = word_addr(tx.addr);
    old_data = expected_data(tx.addr);
    new_data = apply_strb(old_data, tx.data, tx.strb);
    shadow_mem[key] = new_data;

    `uvm_info("axi_scoreboard",
              $sformatf("WRITE model update addr=0x%h data=0x%h strb=0b%b expected_now=0x%h",
                        tx.addr, tx.data, tx.strb, new_data),
              UVM_MEDIUM)
  endfunction

  function void check_read(axi_transaction tx);
    bit [31:0] exp_data;

    num_reads++;

    if (!addr_is_legal(tx.addr)) begin
      if (tx.resp != 2'b10 || tx.data != 32'h0000_0000) begin
        num_mismatches++;
        `uvm_error("axi_scoreboard",
                   $sformatf("Illegal READ addr=0x%h expected data=0x00000000 resp=10 got data=0x%h resp=%b",
                             tx.addr, tx.data, tx.resp))
      end
      return;
    end

    exp_data = expected_data(tx.addr);
    if (tx.resp != 2'b00 || tx.data != exp_data) begin
      num_mismatches++;
      `uvm_error("axi_scoreboard",
                 $sformatf("READ mismatch addr=0x%h expected data=0x%h resp=00 got data=0x%h resp=%b",
                           tx.addr, exp_data, tx.data, tx.resp))
      return;
    end

    `uvm_info("axi_scoreboard",
              $sformatf("READ matched addr=0x%h data=0x%h resp=%b",
                        tx.addr, tx.data, tx.resp),
              UVM_MEDIUM)
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("axi_scoreboard",
              $sformatf("summary: writes=%0d reads=%0d mismatches=%0d",
                        num_writes, num_reads, num_mismatches),
              UVM_LOW)
  endfunction

endclass : axi_scoreboard
