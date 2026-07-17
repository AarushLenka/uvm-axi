// Step 2 file list — self-contained for a single xrun command:
//   xrun -uvm -f flist_step2.sv -l sim/logs/tb_step2.log +UVM_TESTNAME=step2_smoke_test
//
// Order matters: RTL/interface first, then transaction, then agents, then
// sequences, then the UVM-layer testbench, then the physical-layer testbench
// (which defines module tb_step2 that the UVM layer references).

rtl/axi_if.sv
rtl/axi_lite_mem_ctrl.sv
uvm/seqlib/axi_transaction.sv
uvm/agents/axi_sequencer.sv
uvm/agents/axi_driver.sv
uvm/seqlib/axi_base_seq.sv
uvm/seqlib/reset_seq.sv
uvm/seqlib/single_write_seq.sv
sim/tb_step2.sv
sim/tb_step2_core.sv