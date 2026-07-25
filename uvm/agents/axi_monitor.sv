//-------------------------------------------------------------------------
// File: axi_monitor.sv
// Description: AXI4-Lite monitor - reconstructs bus handshakes into transactions.
//
// LEARNING GOALS:
//   - What uvm_monitor is and why it never drives pins.
//   - How analysis ports publish observed transactions without knowing who
//     receives them.
//   - Why AXI write reconstruction must pair AW and W phases carefully.
//
// WHAT IS uvm_monitor?
//   A UVM component that passively samples interface signals and converts
//   pin-level activity back into sequence_item-style transactions.  A monitor
//   does not know about sequences or drivers.  It only watches the protocol and
//   publishes completed observations through a TLM analysis port.
//
// WHY ANALYSIS_PORT?
//   uvm_analysis_port is a one-to-many broadcast.  The monitor calls
//   item_ap.write(tx), and any number of subscribers can receive the same
//   transaction: scoreboard, coverage, protocol logger, etc.  The monitor stays
//   reusable because it does not hold direct handles to those consumers.
//
// AW/W PAIRING PROBLEM:
//   AXI4-Lite has independent write-address (AW) and write-data (W) channels.
//   They may complete on different cycles and, legally, W can arrive before AW.
//   A monitor cannot assume "same cycle" means "same transaction".  This Step 4
//   monitor supports the project simplification of one outstanding write at a
//   time: it waits until one AW handshake and one W handshake have both been
//   observed, then waits for the matching B response and publishes one write.
//   Full AXI4 would need ID/outstanding tracking; that is deliberately outside
//   this AXI4-Lite project scope.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_monitor extends uvm_monitor;

  `uvm_component_utils(axi_monitor)

  virtual axi_if vif;

  // Data flows OUT of the monitor through item_ap.  Subscribers connect their
  // analysis_export/analysis_imp to this port and receive every completed
  // axi_transaction observed on the bus.
  uvm_analysis_port #(axi_transaction) item_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    item_ap = new("item_ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("axi_monitor", "vif not found in config_db")
    end
  endfunction

  task run_phase(uvm_phase phase);
    super.run_phase(phase);

    wait (vif.aresetn === 1'b1);
    @(vif.mon_cb);
    `uvm_info("axi_monitor", "reset released - starting passive bus observation", UVM_MEDIUM)

    fork
      collect_write_transactions();
      collect_read_transactions();
    join
  endtask

  task collect_write_transactions();
    axi_transaction tx;
    logic [31:0]    awaddr_seen;
    logic [31:0]    wdata_seen;
    logic [3:0]     wstrb_seen;

    forever begin
      tx = axi_transaction::type_id::create("write_tx", this);

      // AW and W are independent channels.  The fork lets either one complete
      // first while preserving the non-pipelined assumption: exactly one AW and
      // one W are paired before the monitor looks for the B response.
      fork
        begin
          forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.awvalid && vif.mon_cb.awready) begin
              awaddr_seen = vif.mon_cb.awaddr;
              break;
            end
          end
        end
        begin
          forever begin
            @(vif.mon_cb);
            if (vif.mon_cb.wvalid && vif.mon_cb.wready) begin
              wdata_seen = vif.mon_cb.wdata;
              wstrb_seen = vif.mon_cb.wstrb;
              break;
            end
          end
        end
      join

      forever begin
        @(vif.mon_cb);
        if (vif.mon_cb.bvalid && vif.mon_cb.bready) begin
          tx.is_write = 1'b1;
          tx.addr     = awaddr_seen;
          tx.data     = wdata_seen;
          tx.strb     = wstrb_seen;
          tx.resp     = vif.mon_cb.bresp;
          item_ap.write(tx);
          `uvm_info("axi_monitor",
                    $sformatf("Observed WRITE addr=0x%h data=0x%h strb=0b%b resp=%b",
                              tx.addr, tx.data, tx.strb, tx.resp),
                    UVM_MEDIUM)
          break;
        end
      end
    end
  endtask

  task collect_read_transactions();
    axi_transaction tx;
    logic [31:0]    araddr_seen;

    forever begin
      tx = axi_transaction::type_id::create("read_tx", this);

      forever begin
        @(vif.mon_cb);
        if (vif.mon_cb.arvalid && vif.mon_cb.arready) begin
          araddr_seen = vif.mon_cb.araddr;
          break;
        end
      end

      forever begin
        @(vif.mon_cb);
        if (vif.mon_cb.rvalid && vif.mon_cb.rready) begin
          tx.is_write = 1'b0;
          tx.addr     = araddr_seen;
          tx.data     = vif.mon_cb.rdata;
          tx.strb     = 4'b0000;
          tx.resp     = vif.mon_cb.rresp;
          item_ap.write(tx);
          `uvm_info("axi_monitor",
                    $sformatf("Observed READ addr=0x%h data=0x%h resp=%b",
                              tx.addr, tx.data, tx.resp),
                    UVM_MEDIUM)
          break;
        end
      end
    end
  endtask

endclass : axi_monitor
