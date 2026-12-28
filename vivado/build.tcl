# Batch build for a clean checkout. For an existing project, use the Vivado GUI.
namespace eval ::sha256_build {
    proc build {here} {
        set xdc [file join $here constraints Arty_A7_100_UART.xdc]
        if {![file isfile $xdc]} {error "Missing constraints: $xdc"}
        source [file join $here create_project.tcl]
        foreach run {synth_1 impl_1} {
            if {$run eq "synth_1"} {
                launch_runs $run -jobs 4
            } else {
                launch_runs $run -to_step write_bitstream -jobs 4
            }
            wait_on_run $run
            set job [get_runs $run]
            set state [get_property STATUS $job]
            if {[get_property PROGRESS $job] ne "100%" || ![string match -nocase "*complete*" $state]} {
                error "Vivado run $run ended with status $state. See the run log."
            }
        }
        open_run impl_1
        source [file join $here collect_files.tcl]
        set bit [file join [get_property DIRECTORY [get_runs impl_1]] SHA256_Arty_A7_Top.bit]
        if {![file isfile $bit]} {error "No bitstream found at $bit"}
        puts "Bitstream: $bit"
    }
    build [file dirname [file normalize [info script]]]
}
