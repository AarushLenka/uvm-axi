//-------------------------------------------------------------------------
// File: axi_transaction.sv
// Description: AXI4-Lite transaction descriptor — what to drive, not how.
//
// LEARNING GOALS:
//   - What uvm_sequence_item is and why it's separate from uvm_sequence.
//   - What `uvm_object_utils and field macros buy you (factory registration,
//     automatic copy/compare/print, sprint, pack_bytes).
//   - Why base transactions carry NO address-legality constraints: legality
//     gets applied per-sequence via inline `randomize() with {}` calls.
//     Packing constraints into the item class creates a tangled enable/disable
//     mess as you add more sequences with conflicting requirements.
//
// TRANSACTION ANATOMY:
//   - addr        : target address, not constrained here (see below).
//   - data        : write data (writes) or expected read data (reads).
//   - strb        : byte-lane write strobe, 4 bits for 32-bit bus.
//   - is_write    : 1=write, 0=read.  Drives which channel handshake runs.
//   - resp        : AXI response code, populated by driver/monitor.
//                   2'b00 = OKAY, 2'b10 = SLVERR.  Not randomized.
//   - wait_state_hint : suggested idle cycles between transactions in a
//                   sequence.  Sequencer is NOT obligated to honor this.
//
// WHY NO CONSTRAINTS HERE:
//   The same transaction descriptor gets reused across every sequence.  If
//   addr has a constraint block, you end up adding enable flags or modifying
//   the base class for every new sequence that needs a different address range.
//   Instead: unconstrained field + inline constraint in the sequence's body:
//     `tr.randomize() with { addr inside { ['h0000_0000:'h0000_0FFF] }; };`
//   The item stays reusable; the sequence controls legality.
//-------------------------------------------------------------------------

`include "uvm_macros.svh"
import uvm_pkg::*;

//-------------------------------------------------------------------------
// WHAT IS uvm_sequence_item?
//   A UVM object (extends uvm_object, not uvm_component) that carries data
//   between a sequence and a driver.  A sequence creates it, randomizes it,
//   and sends it to the driver via the sequencer's TLM port (get_next_item).
//   The driver reads the fields and translates them into pin wiggles.
//   Separating WHAT to send (sequence_item) from HOW to send it (driver)
//   is the core of UVM's reusability: same item class, different drivers
//   or interfaces, without changing sequence code.
//-------------------------------------------------------------------------

class axi_transaction extends uvm_sequence_item;

  // Transaction fields.  Note: these default to 0 / '0 at construction.
  // Randomizable fields are declared as rand; non-randomizable (resp) are not.
  rand  logic [31:0] addr;
  rand  logic [31:0] data;
  rand  logic [3:0]  strb;     // 4 byte lanes, 32-bit bus
  rand  bit          is_write; // 1 = write, 0 = read
       logic [1:0]   resp;     // set by driver/monitor — not randomized
  rand  bit   [7:0]  wait_state_hint;

  //-------------------------------------------------------------------------
  // `uvm_object_utils_begin / end
  // WHAT DOES THIS EXPAND TO?
  //   `uvm_object_utils(T) expands to:
  //     static function T type_id::create(string name="")
  //     virtual function void do_print (uvm_printer printer)
  //     virtual function void do_copy   (uvm_object rhs)
  //     virtual function bit  do_compare(uvm_object rhs, uvm_comparer comparer)
  //     virtual function void do_pack   (uvm_packer packer)
  //     virtual function void do_unpack (uvm_packer packer)
  //     const string get_type_name() { return #T; }
  //   `uvm_field_int etc. register each field with the base-class machinery
  //   so do_copy, do_compare, do_print, sprint() all work out of the box.
  //   WITHOUT field macros you'd have to implement these six methods by hand.
  //   With them, the item works with the scoreboard's compare(), the
  //   logger's print, and uvm_default_printer.
  //
  // NOTE ON `uvm_field_* vs NOX (no randomization):
  //   - rand fields (addr, data, strb, is_write, wait_state_hint):
  //     registered with `uvm_field_int so they appear in copy/print/compare.
  //   - resp (non-rand, driven): registered with `uvm_field_int so the
  //     scoreboard can compare it — but randomization skips non-rand fields.
  //   - UVM compares resp values at the end of transactions; it must be present
  //     in the field registration so compare() knows about it.
  //-------------------------------------------------------------------------
  `uvm_object_utils_begin(axi_transaction)
    `uvm_field_int(addr,            UVM_DEFAULT)
    `uvm_field_int(data,            UVM_DEFAULT)
    `uvm_field_int(strb,            UVM_DEFAULT)
    `uvm_field_int(is_write,       UVM_DEFAULT)
    `uvm_field_int(resp,           UVM_DEFAULT)
    `uvm_field_int(wait_state_hint, UVM_DEFAULT)
  `uvm_object_utils_end

  // Constructor: required by UVM factory.
  function new(string name = "axi_transaction");
    super.new(name);
  endfunction

  // do_print is provided automatically by `uvm_object_utils — the field macros
  // register each field with the base class's printer so `print and sprint()
  // show addr, data, strb, is_write, resp, and wait_state_hint correctly.
  // No override needed here.

endclass : axi_transaction