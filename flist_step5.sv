// Step 5 file list.  Compile from repo root:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step5.sv -l sim/logs/tb_step5.log +UVM_TESTNAME=step5_scoreboard_smoke_test
//
// Negative checker proof:
//   xrun -uvm -f flist_step5.sv -l sim/logs/tb_step5_negative.log +UVM_TESTNAME=step5_scoreboard_negative_test
//
// +incdir+. lets axi_pkg.sv resolve its `include "uvm/seqlib/..." paths.

+incdir+.
rtl/axi_if.sv
rtl/axi_lite_mem_ctrl.sv
uvm/axi_pkg.sv
sim/tb_step5.sv
