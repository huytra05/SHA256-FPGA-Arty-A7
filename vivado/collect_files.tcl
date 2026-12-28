# Run after Open Implemented Design. Store new reports separately from the
# published reference data. Missing reference constraints are never inferred.
namespace eval ::sha256_collect {
    proc collect {root} {
        if {[get_property TOP [get_filesets sources_1]] ne "SHA256_Arty_A7_Top"} {
            error "Open the SHA256_Arty_A7_Top project before running this script."
        }
        if {[current_design -quiet] eq ""} {
            error "Select Open Implemented Design first."
        }
        set dir [file join $root build reports [clock format [clock seconds] -format %Y%m%d-%H%M%S]]
        if {[file exists $dir]} {error "Report directory already exists: $dir"}
        file mkdir $dir
        report_utilization -hierarchical -file [file join $dir SHA256_Utilization.rpt]
        report_timing_summary -file [file join $dir SHA256_Timing_Summary.rpt]
        report_power -file [file join $dir SHA256_Power.rpt]
        report_drc -file [file join $dir SHA256_DRC.rpt]
        puts "New reports: $dir"
    }
    collect [file dirname [file dirname [file normalize [info script]]]]
}
