# Fresh, repository-owned PS/PL control design. Existing prototype XPR is unused.
set root [file normalize [file join [file dirname [info script]] ..]]
set output [file join $root build control]
file mkdir $output
cd $output
set_param general.maxThreads 8
create_project -force bitnet_control [file join $output project] -part xck26-sfvc784-2LV-c
add_files [list [file join $root rtl ternary_dot.sv] [file join $root rtl bitnet_control.sv] [file join $root rtl bitnet_control_wrapper.v]]
create_bd_design system
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 ps]
# Linux/boot firmware owns PS initialization. Only PL interfaces are configured
# here; no generated PS init script is run during runtime FPGA activation.
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__MAXIGP0__DATA_WIDTH {128} \
    CONFIG.PSU__USE__M_AXI_GP1 {0} \
    CONFIG.PSU__USE__M_AXI_GP2 {0} \
    CONFIG.PSU__USE__S_AXI_GP0 {0} \
    CONFIG.PSU__USE__S_AXI_GP1 {0} \
    CONFIG.PSU__USE__S_AXI_GP2 {0} \
    CONFIG.PSU__USE__S_AXI_GP3 {0} \
    CONFIG.PSU__USE__S_AXI_GP4 {0} \
    CONFIG.PSU__USE__S_AXI_GP5 {0} \
    CONFIG.PSU__USE__IRQ0 {1} \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100} \
] $ps
set reset [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 reset]
set control [create_bd_cell -type module -reference bitnet_control_wrapper control]
set fabric [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 fabric]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $fabric
set interrupt [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 interrupt]
set_property -dict [list CONFIG.NUM_PORTS {1}] $interrupt
connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins ps/maxihpm0_fpd_aclk] [get_bd_pins fabric/aclk] [get_bd_pins reset/slowest_sync_clk] [get_bd_pins control/clk]
connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins reset/ext_reset_in]
connect_bd_net [get_bd_pins reset/peripheral_aresetn] [get_bd_pins fabric/aresetn] [get_bd_pins control/resetn]
connect_bd_intf_net [get_bd_intf_pins ps/M_AXI_HPM0_FPD] [get_bd_intf_pins fabric/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins fabric/M00_AXI] [get_bd_intf_pins control/s_axi]
connect_bd_net [get_bd_pins control/irq] [get_bd_pins interrupt/In0]
connect_bd_net [get_bd_pins interrupt/dout] [get_bd_pins ps/pl_ps_irq0]
assign_bd_address -offset 0xA4000000 -range 64K -target_address_space [get_bd_addr_spaces ps/Data] [get_bd_addr_segs control/s_axi/reg0] -force
validate_bd_design
save_bd_design
generate_target all [get_files system.bd]
set wrapper [make_wrapper -files [get_files system.bd] -top]
add_files -norecurse $wrapper
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "Synthesis failed" }
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "Implementation failed" }
open_run impl_1
report_utilization -file [file join $output utilization.rpt]
report_timing_summary -file [file join $output timing.rpt]
set setup_slack [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set hold_slack [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
if {$setup_slack < 0 || $hold_slack < 0} { error "Timing failed: WNS=$setup_slack WHS=$hold_slack" }
file copy -force [file join $output project bitnet_control.runs impl_1 system_wrapper.bit] [file join $output bitnet-control.bit]
write_hw_platform -fixed -include_bit -force -file [file join $output bitnet-control.xsa]
puts "PASS: board control bitstream built; WNS=$setup_slack WHS=$hold_slack"
