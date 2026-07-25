//-------------------------------------------------------------------------
// File: axi_driver.sv
// Description: UVM driver - translates transactions into pin wiggles.
//
// LEARNING GOALS:
//   - uvm_driver lifecycle: get_next_item -> drive -> item_done.
//   - AXI4-Lite write handshake: AW phase -> W phase -> B phase.
//   - The ONE RULE that breaks simulations constantly (see below).
//   - Why wait_state_hint is advisory, not enforced by the driver here.
//
// WHAT IS uvm_driver?
//   A uvm_component that pulls sequence_items off the sequencer via
//   `seq_item_port.get_next_item(tx)`, decodes the transaction fields,
//   wiggles interface pins according to protocol, then calls `item_done()`.
//   Separating WHAT to send (sequence) from HOW to send it (driver) is what
//   lets you reuse the same sequence against a different interface/protocol
//   by swapping the driver - the sequence never changes.
//
// THE ONE AXI RULE THAT BREAKS EVERYTHING:
//   AXI4-Lite is VALID/READY - NOT REQUEST/ACK.  The master drives VALID high
//   and MUST HOLD IT HIGH until the slave drives READY high on the SAME CLOCK
//   EDGE (the handshake completes when both are high simultaneously).
//   If you deassert VALID before the handshake completes, the slave may have
//   already accepted the beat but your deassertion looks like cancellation.
//
//   Broken pattern (the most common bug):
//     @(posedge clk);          // drive data
//     awvalid <= 1;             // assert
//     wait (axi.awready);       // wait for slave
//     awvalid <= 0;             // BUG: deasserts BEFORE the clk edge where
//                               // both awvalid AND awready were high
//   Correct pattern:
//     @(posedge clk);
//     awvalid <= 1;
//     wait (axi.awready);       // completes on posedge clk where both high
//     @(posedge clk);           // advance one edge - handshake is DONE
//     awvalid <= 0;             // NOW safe to deassert
//
//   Same applies to wvalid/wready, bready, arvalid/arready, rready.
//
// HANDSHAKE SEQUENCE (WRITE):
//   1. AW channel: master drives awaddr+awvalid; slave drives awready.
//      Handshake completes when both high.  AW and W can arrive in either
//      order - the DUT captures each independently and proceeds when both done.
//   2. W channel:  master drives wdata+wstrb+wvalid; slave drives wready.
//   3. B channel: slave drives bresp+bvalid; master drives bready.
//
// WHAT wait_state_hint DOES:
//   Advisory payload in the transaction telling the driver "insert ~N idle
//   cycles between transactions."  Here we implement it with a simple repeat
//   loop.  Later (Step 3+) you can gate it by a config_db setting so you can
//   disable it without changing sequence code.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

class axi_driver extends uvm_driver #(axi_transaction);

  // Pointer to the full virtual interface - set via config_db.
  // The driver accesses clocking-block signals as vif.drv_cb.signame.
  virtual axi_if vif;

  `uvm_component_utils(axi_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  //-----------------------------------------------------------------------
  // build_phase: pull the virtual interface handle from config_db.
  //   The agent (or env, whichever wires this driver) calls
  //   `set_config_virtual_interface("dev.*", "vif", my_interface);
  //   We retrieve it here.  Getting this right means the run-time link
  //   between UVM component and simulatable interface is established.
  //-----------------------------------------------------------------------
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("axi_driver", "vif not set via config_db")
    end
  endfunction

  //-----------------------------------------------------------------------
  // run_phase: canonical UVM driver loop.
  //
  //   super.run_phase(phase)   <- empty in uvm_component, returns immediately.
  //                              Safe to call; keeps inheritance chain intact.
  //
  //   RESET DISCIPLINE:
  //   The driver must not treat READY high during reset as a real AXI
  //   handshake.  The DUT's sequential state is being reset, so any AW/W beat
  //   presented before aresetn rises is ignored by the DUT even if combinational
  //   READY happens to read as 1.  Wait for reset release before pulling items
  //   from the sequencer.
  //
  //   NO driver-owned objection.  The TEST owns the run_phase objection (raise
  //   before starting the sequence, drop after).  If the driver raised its own
  //   objection and a sequence never finished, the phase would never end.
  //   Keeping objection lifetime in the test is the standard company pattern.
  //
  //   NO fork/join here.  The forever loop IS the driver process; the task body
  //   itself is the thread the phasing scheduler spawns, and we block inside
  //   get_next_item until an item arrives.  Forking an extra loop and returning
  //   from run_phase immediately is a common mistake that lets the parent phase
  //   think the driver finished early.
  //
  //   DECLARATION ORDER: Xcelium enforces decl-before-statement in this
  //   non-ANSI task body, so `axi_transaction tx;` precedes any statement.
  //-----------------------------------------------------------------------
  task run_phase(uvm_phase phase);
    axi_transaction tx;

    super.run_phase(phase);  // empty/safe in uvm_component; returns immediately

    `uvm_info("DRV", "run_phase ENTERED - about to drive 0s and enter get_next_item loop", UVM_LOW)

    // Drive everything to known 0 at start so post-reset state is clean.
    vif.drv_cb.awaddr  <= '0;
    vif.drv_cb.awvalid <= '0;
    vif.drv_cb.wdata   <= '0;
    vif.drv_cb.wstrb   <= '0;
    vif.drv_cb.wvalid  <= '0;
    vif.drv_cb.bready  <= '0;
    vif.drv_cb.araddr  <= '0;
    vif.drv_cb.arvalid <= '0;
    vif.drv_cb.rready  <= '0;

    wait (vif.aresetn === 1'b1);
    @(vif.drv_cb);
    `uvm_info("DRV", "reset released - driver ready for sequence items", UVM_LOW)

    forever begin
      // get_next_item blocks until a sequence's start_item/finish_item is
      // granted by the sequencer (which inherits uvm_sequencer_base::run_phase
      // grant machinery - see axi_sequencer.sv).  Standard blocking driver loop.
      `uvm_info("DRV", "calling get_next_item (blocking until sequencer grants)", UVM_LOW)
      seq_item_port.get_next_item(req);
      `uvm_info("DRV", "GOT item from sequencer - grant worked", UVM_LOW)

      // Use the sequencer-provided item handle directly.  The sequence is
      // blocked inside finish_item() until this driver calls item_done(), so it
      // is safe for the driver to populate response fields on the same object.
      // If we cloned here, tx.resp would update only the private copy and the
      // sequence would still print X after finish_item() returned.
      tx = req;

      if (tx.is_write)
        drive_write(tx);
      else
        drive_read(tx);

      // item_done unblocks the sequence's finish_item() call and frees the
      // sequencer to grant the next item.
      `uvm_info("DRV", "calling item_done", UVM_LOW)
      seq_item_port.item_done();
      `uvm_info("DRV", "item_done returned", UVM_LOW)

      // Advisory idle gap between transactions (wait_state_hint cycles).
      repeat (tx.wait_state_hint) @(vif.drv_cb);
    end
  endtask

  //-----------------------------------------------------------------------
  // drive_write: AW channel -> W channel -> B response.
  //
  // STEP-BY-STEP PROTOCOL (for SimVision waveform review):
  //   T=0:  driver assigns awaddr/awvalid/bready through drv_cb.  With this
  //         interface's output #1 skew, those signals are driven 1 ns after the
  //         current clocking event and are stable before the next posedge.
  //   T=1:  next posedge clk - DUT samples the AW channel.
  //         If DUT's internal state allows (not busy), awready=1 means the DUT
  //         captured the AW address.  The same rule is applied later to WVALID
  //         and WREADY when this driver sends the data phase.
  //         AXI rule: a channel handshakes only when that channel's VALID and
  //         READY are high on the SAME posedge.
  //   T=1:  The handshake COMPLETES when both VALID and READY are high at that
  //         same clock edge.
  //   T=2:  posedge - DUT enters response phase, later asserts bvalid.
  //         bvalid=1 arrives on some subsequent posedge.
  //   T=N:  Master sees bvalid=1, must hold bready=1 through that posedge.
  //         Handshake completes: bvalid & bready both high at posedge.
  //         Driver deasserts bready.
  //
  // THE CRITICAL DETAIL: VALID STAYS HIGH UNTIL HANDSHAKE.
  //   We do NOT deassert awvalid on the same cycle we see awready.
  //   We wait one full extra clock cycle AFTER seeing awready before
  //   deasserting.  Same with wvalid.  This is the bug that breaks AXI.
  //-----------------------------------------------------------------------
  task drive_write(axi_transaction tx);
    `uvm_info("axi_driver", $sformatf("WRITE addr=0x%h data=0x%h strb=0b%b", tx.addr, tx.data, tx.strb), UVM_LOW)

    // Phase 1: AW address handshake.
    // Wait one cycle for reset to fully settle before driving first transaction.
    `uvm_info("DRV", "W-phase1: wait 1 cycle", UVM_LOW)
    @(vif.drv_cb);
    `uvm_info("DRV", "W-phase1: back from first @(drv_cb)", UVM_LOW)

    // Assert BREADY now and hold it through the whole transaction.  The DUT
    // will not lower BVALID until it sees BREADY high on a posedge where
    // BVALID is also high.  If we never assert BREADY, the B handshake never
    // completes and the driver deadlocks waiting for BVALID to fall.  This is
    // the single most common AXI driver bug - assert BREADY early, hold it.
    vif.drv_cb.bready  <= 1'b1;

    vif.drv_cb.awaddr  <= tx.addr;
    vif.drv_cb.awvalid <= 1'b1;

    // Wait for slave to assert awready.  The wait() suspends this task until
    // the condition is true.  AXI rule: both VALID and READY must be high on
    // the SAME posedge for the handshake to complete.
    `uvm_info("DRV", "W-phase1: wait awready", UVM_LOW)
    wait (vif.drv_cb.awready === 1'b1);
    `uvm_info("DRV", "W-phase1: awready seen", UVM_LOW)

    // Advance one full clock edge before deasserting.  The handshake completed
    // on the edge where wait() resumed.  We deassert on the NEXT edge so the
    // slave has a clean full cycle of (VALID & READY) before VALID drops.
    @(vif.drv_cb);
    vif.drv_cb.awvalid <= 1'b0;
    vif.drv_cb.awaddr  <= '0;

    // Phase 2: W data + strobe handshake.
    // AW and W can complete in either order per AXI spec.  DUT captures each
    // independently and proceeds when both arrive.  We drive W immediately
    // after AW completes, which is fine - if DUT already captured W first,
    // the awaddr_valid flag gets set and it proceeds.
    @(vif.drv_cb);
    vif.drv_cb.wdata   <= tx.data;
    vif.drv_cb.wstrb   <= tx.strb;
    vif.drv_cb.wvalid  <= 1'b1;

    `uvm_info("DRV", "W-phase2: wait wready", UVM_LOW)
    wait (vif.drv_cb.wready === 1'b1);
    `uvm_info("DRV", "W-phase2: wready seen", UVM_LOW)

    @(vif.drv_cb);
    vif.drv_cb.wvalid  <= 1'b0;
    vif.drv_cb.wdata   <= '0;
    vif.drv_cb.wstrb   <= '0;

    // Phase 3: B response - wait for slave to drive bvalid.
    // BREADY is already high (asserted at the top).  When BVALID rises, the
    // handshake completes on the next posedge where both are high.
    `uvm_info("DRV", "W-phase3: wait bvalid", UVM_LOW)
    wait (vif.drv_cb.bvalid === 1'b1);
    `uvm_info("DRV", $sformatf("W-phase3: bvalid seen, bresp=%b", vif.drv_cb.bresp), UVM_LOW)

    // Capture response.  bresp is a clocking-block input sampled at the edge.
    tx.resp = vif.drv_cb.bresp;

    // Advance one edge so the slave sees (BVALID & BREADY) high for a full
    // cycle, then deassert BREADY.  After this edge the slave clears BVALID.
    @(vif.drv_cb);
    vif.drv_cb.bready  <= 1'b0;

    // Wait for bvalid to deassert (handshake fully settled before next transaction).
    `uvm_info("DRV", "W-phase3: wait bvalid->0", UVM_LOW)
    wait (vif.drv_cb.bvalid === 1'b0);
    `uvm_info("DRV", "W-phase3: bvalid dropped", UVM_LOW)

    `uvm_info("axi_driver", $sformatf("WRITE DONE resp=%b", tx.resp), UVM_LOW)
  endtask

  //-----------------------------------------------------------------------
  // drive_read: AR channel -> R response.
  //
  // AXI4-Lite read has two channels:
  //   1. AR: master sends address with ARVALID, slave accepts with ARREADY.
  //   2. R : slave returns RDATA/RRESP with RVALID, master accepts with RREADY.
  //
  // Same VALID/READY rule as writes:
  //   ARVALID stays high until ARREADY is seen on a clock edge.
  //   RREADY is asserted before waiting for RVALID and held through the
  //   RVALID/RREADY edge so the slave can retire the response.
  //-----------------------------------------------------------------------
  task drive_read(axi_transaction tx);
    `uvm_info("axi_driver", $sformatf("READ addr=0x%h", tx.addr), UVM_LOW)

    @(vif.drv_cb);

    // Be ready for the data response before issuing AR.  This keeps the
    // response phase simple: once the DUT raises RVALID, the handshake can
    // complete immediately on a clock edge where RREADY is already high.
    vif.drv_cb.rready  <= 1'b1;
    vif.drv_cb.araddr  <= tx.addr;
    vif.drv_cb.arvalid <= 1'b1;

    `uvm_info("DRV", "R-phase1: wait arready", UVM_LOW)
    wait (vif.drv_cb.arready === 1'b1);
    `uvm_info("DRV", "R-phase1: arready seen", UVM_LOW)

    @(vif.drv_cb);
    vif.drv_cb.arvalid <= 1'b0;
    vif.drv_cb.araddr  <= '0;

    `uvm_info("DRV", "R-phase2: wait rvalid", UVM_LOW)
    wait (vif.drv_cb.rvalid === 1'b1);
    `uvm_info("DRV", $sformatf("R-phase2: rvalid seen, rdata=0x%h rresp=%b",
                                vif.drv_cb.rdata, vif.drv_cb.rresp), UVM_LOW)

    tx.data = vif.drv_cb.rdata;
    tx.resp = vif.drv_cb.rresp;

    @(vif.drv_cb);
    vif.drv_cb.rready <= 1'b0;

    `uvm_info("DRV", "R-phase2: wait rvalid->0", UVM_LOW)
    wait (vif.drv_cb.rvalid === 1'b0);
    `uvm_info("DRV", "R-phase2: rvalid dropped", UVM_LOW)

    `uvm_info("axi_driver", $sformatf("READ DONE data=0x%h resp=%b", tx.data, tx.resp), UVM_LOW)
  endtask

endclass : axi_driver
