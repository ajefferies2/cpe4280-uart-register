# Pure Tcl helper: timing success is meaningful only if sequential paths have
# clocks and constraints. Board input/output delay policy is reported separately.
proc require_timing_coverage {report_file} {
    set stream [open $report_file r]
    set report [read $stream]
    close $stream
    set problems {}
    foreach category {no_clock unconstrained_internal_endpoints} {
        set expression [format {checking %s \(([0-9]+)\)} $category]
        if {![regexp $expression $report -> count]} {
            error "Missing $category coverage result in $report_file"
        }
        if {$count != 0} { lappend problems "$category=$count" }
    }
    if {[llength $problems]} {
        error "Incomplete timing coverage: [join $problems {, }]; see $report_file"
    }
}
