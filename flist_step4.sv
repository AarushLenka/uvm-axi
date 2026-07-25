// Step 4 file list.  Compile from repo root:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step4.sv -l sim/logs/tb_step4.log +UVM_TESTNAME=step4_monitor_smoke_test
//
// +incdir+. lets axi_pkg.sv resolve its `include "uvm/seqlib/..." paths.

+incdir+.
rtl/axi_if.sv
rtl/axi_lite_mem_ctrl.sv
uvm/axi_pkg.sv
sim/tb_step4.sv
