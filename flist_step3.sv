// Step 3 file list.  Compile from repo root:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step3.sv -l sim/logs/tb_step3.log +UVM_TESTNAME=step3_smoke_test
//
// +incdir+. lets axi_pkg.sv resolve its `include "uvm/seqlib/..." paths.

+incdir+.
rtl/axi_if.sv
rtl/axi_lite_mem_ctrl.sv
uvm/axi_pkg.sv
sim/tb_step3.sv
