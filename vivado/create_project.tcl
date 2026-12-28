# Run in a fresh Vivado 2025.2 session. Build output stays under build/.
namespace eval ::sha256_project {
    proc create {root} {
        set out [file join $root build sha256]
        if {[file exists $out]} {
            error "Output exists: $out. Open the existing .xpr or choose a fresh build directory."
        }
        set rtl [lsort [glob -directory [file join $root rtl] *.sv]]
        set vectors [file normalize [file join $root tb vectors]]
        set xdc [file join $root vivado constraints Arty_A7_100_UART.xdc]
        foreach f {SHA256ShortMsg.rsp SHA256LongMsg.rsp SHA256Monte.rsp} {
            if {![file isfile [file join $vectors $f]]} {error "Missing NIST file: $f"}
        }
        create_project sha256 $out -part xc7a35ticsg324-1L
        add_files -fileset sources_1 -norecurse $rtl
        set_property top SHA256_Arty_A7_Top [get_filesets sources_1]
        if {[file isfile $xdc]} {
            add_files -fileset constrs_1 -norecurse $xdc
        } else {
            puts "WARNING: Missing $xdc. Use simulation only until the original XDC is added."
        }
        # Only the three benches with archived evidence are active. The working
        # copies use an absolute vector path regardless of XSim's working folder.
        set simdir [file join $out nist_tb]
        file mkdir $simdir
        set benches [list [file join $root tb tb_SHA256_Core.sv]]
        foreach stem {tb_SHA256_MonteCarlo tb_SHA256_UART_NIST} {
            set input [open [file join $root tb $stem.sv] r]
            fconfigure $input -encoding utf-8
            set text [read $input]
            close $input
            if {[string first {"tb/vectors"} $text] < 0} {
                error "Check VECTOR_DIR in $stem.sv"
            }
            set text [string map [list {"tb/vectors"} [format {"%s"} $vectors] \
                {parameter integer RUN_LONG = 0;} {parameter integer RUN_LONG = 1;}] $text]
            set tmp [file join $simdir $stem.sv]
            set output [open $tmp w]
            fconfigure $output -encoding utf-8 -translation lf
            puts -nonewline $output $text
            close $output
            lappend benches $tmp
        }
        add_files -fileset sim_1 -norecurse $benches
        set_property top tb_SHA256_Core [get_filesets sim_1]
        set_property xsim.simulate.runtime all [get_filesets sim_1]
        set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
        update_compile_order -fileset sources_1
        update_compile_order -fileset sim_1
        puts "Project created: [file join $out sha256.xpr]"
    }
    create [file dirname [file dirname [file normalize [info script]]]]
}
