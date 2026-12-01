# JTAG programming only; does not write persistent configuration flash.
# vivado -mode batch -source scripts/program.tcl -tclargs /absolute/path/design.bit
if {[llength $argv] != 1} { error "Provide one bitstream path" }
set bitstream [file normalize [lindex $argv 0]]
if {![file isfile $bitstream]} { error "Bitstream not found: $bitstream" }
open_hw_manager
connect_hw_server -url localhost:3121
set targets [get_hw_targets]
if {[llength $targets] != 1} { error "Expected one connected JTAG target, found [llength $targets]" }
current_hw_target [lindex $targets 0]
open_hw_target
set devices [get_hw_devices -filter {PART == xc7a35t}]
if {[llength $devices] != 1} { error "Expected one Basys3 xc7a35t device, found [llength $devices]" }
set device [lindex $devices 0]
current_hw_device $device
set_property PROGRAM.FILE $bitstream $device
program_hw_devices $device
refresh_hw_device $device
puts "PROGRAM_PASS $device $bitstream"
close_hw_target
close_hw_manager
