//-------------------------------------------------------------------------
// File: axi_driver.sv
// Description: UVM driver — translates transactions into pin wiggles.
//
// LEARNING GOALS:
//   - uvm_driver lifecycle: get_next_item → drive → item_done.
//   - AXI4-Lite write handshake: AW phase → W phase → B phase.
//   - The ONE RULE that breaks simulations constantly (see below).
//   - Why wait_state_hint is advisory, not enforced by the driver here.
//
// WHAT IS uvm_driver?
//   A uvm_component that pulls sequence_items off the sequencer via
//   `seq_item_port.get_next_item(tx)`, decodes the transaction fields,
//   wiggles interface pins according to protocol, then calls `item_done()`.
//   Separating WHAT to send (sequence) from HOW to send it (driver) is what
//   lets you reuse the same sequence against a different interface/protocol
//   by swapping the driver — the sequence never changes.
//
// THE ONE AXI RULE THAT BREAKS EVERYTHING:
//   AXI4-Lite is VALID/READY — NOT REQUEST/ACK.  The master drives VALID high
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
//     @(posedge clk);           // advance one edge — handshake is DONE
//     awvalid <= 0;             // NOW safe to deassert
//
//   Same applies to wvalid/wready, bready, arvalid/arready, rready.
//
// HANDHSAKE SEQUENCE (WRITE):
//   1. AW channel: master drives awaddr+awvalid; slave drives awready.
//      Handshake completes when both high.  AW and W can arrive in either
//      order — the DUT captures each independently and proceeds when both done.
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

  // Pointer to the full virtual interface — set via config_db.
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
  // run_phase: main loop.  Runs forever:
  //   - Wait for sequencer to give us a transaction (seq_item_port.get_next_item).
  //   - Decode is_write field.
  //   - Execute the appropriate drive task.
  //   - Return the item to the sequencer (item_done).
  //   - Optionally idle (wait_state_hint).
  //-----------------------------------------------------------------------
  task run_phase(uvm_phase phase);
    // Local variable must precede all statements (Xcelium decl-before-stmt rule).
    axi_transaction tx;
    int timeout_cycles;
    int idle_cycles;

    // Keep phase alive while the forked drive process runs.
    // The test has already raised the phase objection; we just hold it.
    phase.raise_objection(this);

    fork
      begin
        // Drive everything to known 0 at start.
        vif.drv_cb.awaddr  <= '0;
        vif.drv_cb.awvalid <= '0;
        vif.drv_cb.wdata   <= '0;
        vif.drv_cb.wstrb   <= '0;
        vif.drv_cb.wvalid  <= '0;
        vif.drv_cb.bready  <= '0;
        vif.drv_cb.araddr  <= '0;
        vif.drv_cb.arvalid <= '0;
        vif.drv_cb.rready  <= '0;

        forever begin
          timeout_cycles = 0;

          // try_next_item: non-blocking.  Returns null if no item granted yet.
          // Loop polling until the sequence delivers an item or we timeout.
          // The test's phase objection keeps this loop alive.
          do begin
            @(vif.drv_cb);
            idle_cycles++;
            timeout_cycles++;
          end while ((seq_item_port.try_next_item(req) == null)
                     && (timeout_cycles < 10000));

          if (timeout_cycles >= 10000) begin
            `uvm_error("axi_driver", "timeout waiting for seq_item_port — deadlocked?")
            phase.drop_objection(this);
            disable drive_loop;
          end

          if (req != null) begin
            $cast(tx, req.clone());
            if (tx.is_write)
              drive_write(tx);
            else
              drive_read(tx);

            // Unblocks the sequence's finish_item().
            seq_item_port.item_done();

            repeat (tx.wait_state_hint) @(vif.drv_cb);
            idle_cycles = 0;
          end
        end
      end
    join_none
    // join_none: parent returns immediately.  The forked block runs concurrently.
    // phase.drop_objection called in the fork above when done/timeout, or
    // by the test's run_phase after repeat(60) cycles it drops the top-level objection.
  endtask

  //-----------------------------------------------------------------------
  // drive_write: AW channel → W channel → B response.
  //
  // STEP-BY-STEP PROTOCOL (for SimVision waveform review):
  //   T=0:  awaddr=addr, awvalid=1 set BEFORE posedge (via clocking skew #1).
  //         wdata=data, wstrb=strb, wvalid=1 set BEFORE posedge.
  //         bready=1 set BEFORE posedge (master ready for response).
  //   T=1:  posedge clk — DUT samples AW + W channels.
  //         If DUT's internal state allows (not busy), it asserts:
  //           awready=1 (DUT captured AW address)
  //           wready=1  (DUT captured W data)
  //         The AXI rule: both valid and ready must be high on the SAME posedge.
  //   T=1:  After the posedge resolves, the handshake COMPLETES:
  //           axilite: both VALID and READY high at clock edge
  //   T=2:  posedge — DUT enters response phase, later asserts bvalid.
  //         bvalid=1 arrives on some subsequent posedge.
  //   T=N:  Master sees bvalid=1, must hold bready=1 through that posedge.
  //         Handshake completes: bvalid & bready both high at posedge.
  //         Driver deasserts bready.
  //
  // THE CRITICAL DETAIL: VALID STAYS HIGH UNTIL HANDHSAKE.
  //   We do NOT deassert awvalid on the same cycle we see awready.
  //   We wait one full extra clock cycle AFTER seeing awready before
  //   deasserting.  Same with wvalid.  This is the bug that breaks AXI.
  //-----------------------------------------------------------------------
  task drive_write(axi_transaction tx);
    `uvm_info("axi_driver", $sformatf("WRITE addr=0x%h data=0x%h strb=0b%b", tx.addr, tx.data, tx.strb), UVM_HIGH)

    // Phase 1: AW address handshake.
    // Wait one cycle for reset to fully settle before driving first transaction.
    @(vif.drv_cb);

    // Assert BREADY now and hold it through the whole transaction.  The DUT
    // will not lower BVALID until it sees BREADY high on a posedge where
    // BVALID is also high.  If we never assert BREADY, the B handshake never
    // completes and the driver deadlocks waiting for BVALID to fall.  This is
    // the single most common AXI driver bug — assert BREADY early, hold it.
    vif.drv_cb.bready  <= 1'b1;

    vif.drv_cb.awaddr  <= tx.addr;
    vif.drv_cb.awvalid <= 1'b1;

    // Wait for slave to assert awready.  The wait() suspends this task until
    // the condition is true.  AXI rule: both VALID and READY must be high on
    // the SAME posedge for the handshake to complete.
    wait (vif.drv_cb.awready === 1'b1);

    // Advance one full clock edge before deasserting.  The handshake completed
    // on the edge where wait() resumed.  We deassert on the NEXT edge so the
    // slave has a clean full cycle of (VALID & READY) before VALID drops.
    @(vif.drv_cb);
    vif.drv_cb.awvalid <= 1'b0;
    vif.drv_cb.awaddr  <= '0;

    // Phase 2: W data + strobe handshake.
    // AW and W can complete in either order per AXI spec.  DUT captures each
    // independently and proceeds when both arrive.  We drive W immediately
    // after AW completes, which is fine — if DUT already captured W first,
    // the awaddr_valid flag gets set and it proceeds.
    @(vif.drv_cb);
    vif.drv_cb.wdata   <= tx.data;
    vif.drv_cb.wstrb   <= tx.strb;
    vif.drv_cb.wvalid  <= 1'b1;

    wait (vif.drv_cb.wready === 1'b1);

    @(vif.drv_cb);
    vif.drv_cb.wvalid  <= 1'b0;
    vif.drv_cb.wdata   <= '0;
    vif.drv_cb.wstrb   <= '0;

    // Phase 3: B response — wait for slave to drive bvalid.
    // BREADY is already high (asserted at the top).  When BVALID rises, the
    // handshake completes on the next posedge where both are high.
    wait (vif.drv_cb.bvalid === 1'b1);

    // Capture response.  bresp is a clocking-block input sampled at the edge.
    tx.resp = vif.drv_cb.bresp;

    // Advance one edge so the slave sees (BVALID & BREADY) high for a full
    // cycle, then deassert BREADY.  After this edge the slave clears BVALID.
    @(vif.drv_cb);
    vif.drv_cb.bready  <= 1'b0;

    // Wait for bvalid to deassert (handshake fully settled before next transaction).
    wait (vif.drv_cb.bvalid === 1'b0);

    `uvm_info("axi_driver", $sformatf("WRITE DONE resp=%b", tx.resp), UVM_HIGH)
  endtask

  //-----------------------------------------------------------------------
  // drive_read: AR channel → R response.
  //   Added in Step 3 — stub here so Step 2 compilation succeeds.
  //-----------------------------------------------------------------------
  task drive_read(axi_transaction tx);
    `uvm_info("axi_driver", "drive_read stub (Step 3)", UVM_HIGH)
    @(vif.drv_cb);
  endtask

endclass : axi_driver