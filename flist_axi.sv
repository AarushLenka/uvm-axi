// Full AXI UVM file list.  Compile from repo root:
//   rm -rf xcelium.d INCA_libs
//   xrun -uvm -coverage all -f flist_axi.sv -l sim/logs/axi_smoke.log +UVM_TESTNAME=axi_smoke_test
//
// +incdir+. lets axi_pkg.sv resolve its `include "uvm/..." paths.

+incdir+.
rtl/axi_if.sv
rtl/axi_lite_mem_ctrl.sv
uvm/axi_pkg.sv
sim/tb_axi.sv
