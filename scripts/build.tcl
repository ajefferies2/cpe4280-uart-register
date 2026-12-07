# Run from a fresh build directory via build.py.
set root [file normalize [file join [file dirname [info script]] ..]]
set stage [lindex $argv 0]
if {$stage ni {synth bitstream}} { error "Stage must be synth or bitstream" }
set_param general.maxThreads 2
foreach name {uart_rx uart_tx uart_app uart_replies hex_display uart_register_top} {
    read_verilog -sv [file join $root rtl ${name}.sv]
}
read_xdc [file join $root constraints basys3.xdc]
set generics {}
if {[info exists ::env(RECOVERY_KEY_FILE)]} {
    set stream [open $::env(RECOVERY_KEY_FILE) r]
    set key [string trim [read $stream]]
    close $stream
    if {![regexp {^[0-9a-fA-F]{32}$} $key] || [regexp {^0+$} $key]} {
        error "Recovery key file must contain 32 hexadecimal digits and cannot be all zero"
    }
    set generics [list -generic "RECOVERY_KEY=128'h${key}"]
}
synth_design -top uart_register_top -part xc7a35tcpg236-1 {*}$generics
write_checkpoint -force synth.dcp
report_utilization -file utilization_synth.rpt
report_drc -file drc_synth.rpt
report_timing_summary -report_unconstrained -file timing_synth.rpt
report_cdc -details -file cdc_synth.rpt
check_timing -verbose -file check_timing_synth.rpt
source [file join $root scripts check_timing_coverage.tcl]
require_timing_coverage check_timing_synth.rpt
# Ensure the asynchronous exceptions actually reach the intended registers.
foreach endpoint {receiver/rx_meta_reg/D reset_meta_reg/D} {
    if {[llength [get_pins $endpoint]] != 1} { error "Missing synchronizer: $endpoint" }
}
if {$stage eq "bitstream"} {
    opt_design
    place_design
    route_design
    write_checkpoint -force routed.dcp
    report_utilization -file utilization_routed.rpt
    report_timing_summary -report_unconstrained -file timing_routed.rpt
    report_drc -file drc_routed.rpt
    report_cdc -details -file cdc_routed.rpt
    check_timing -verbose -file check_timing_routed.rpt
    require_timing_coverage check_timing_routed.rpt
    foreach type {max min} {
        if {[llength [get_timing_paths -delay_type $type -slack_lesser_than 0 -max_paths 1]]} {
            error "Routed $type timing violation"
        }
    }
    if {[llength [get_drc_violations -filter {SEVERITY == Error}]]} {
        error "Implementation DRC error"
    }
    write_bitstream -force uart_register_top.bit
}
puts "BUILD_PASS $stage"
