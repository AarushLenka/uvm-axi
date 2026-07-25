// Step 2 file list.  Compile from repo root:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -f flist_step2.sv -l sim/logs/tb_step2.log +UVM_TESTNAME=step2_smoke_test
//
// +incdir+. lets axi_pkg.sv resolve its `include "uvm/seqlib/..." paths.
// Only the package + RTL + tb are listed; the class files are pulled in by
// axi_pkg.sv via `include, NOT compiled as separate units (which would make
// their classes invisible across units).

+incdir+.
rtl/axi_if.sv
rtl/axi_lite_mem_ctrl.sv
uvm/axi_pkg.sv
sim/tb_step2.sv
