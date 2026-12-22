# build.tcl for MiSTeryNano

# This tcl script controls the entire MiSTeryNano build process for all Gowin based
# board variants. It also generates config files, cst and sdc files and it creates
# GPRJ and JSON files to be used with the IDE.

if {$argc == 0} {
    puts "Usage: $argv0 <device> <optons...>"
    puts "       device: nano20k gw5a_25"
    puts "       options:"
    puts "               nano20k: lcd   - build lcd variant"
    exit 1
}

set config "atarist"
set dev [lindex $argv 0]
set options [lrange $argv 1 end]

# default settings
set board "unset"
set defines [list "GOWIN" "ENABLE_FX68K"]
set dev_path "."

# list of cst and sdc files. Since gowin only allows
# one of these files, this has to be assembled if more
# than one is being used
set cst [list]
set sdc [list]

# ------------------------------------------------------------
# --------------------- GPRJ generator -----------------------
# ------------------------------------------------------------

# Gowin supports two main build processes. One through the ide
# using *.gprj and *.json files and one through tcl scripts using
# the command line. These files have vastly different formats but
# serve the same purpose. This involves the risk that these use
# different options and build different cores for the same setup.
# This tcl script thus re-generates the gprj/ide related files
# in an attempt to force both build processes to stay in sync.

# Wrapper for the gowin provided functions. Create lists of
# files to be able to write the final gprj

set device [list]
proc set_device_info { pn version name desc } {
    global device
    if { $version != "" } {
	set_device $pn -device_version $version -name $name
    } else {
	set_device $pn -name $name
    }
    
    set device [list $name $pn $desc ]
}

set files_verilog [list]
proc add_file_v { filename } {
    global files_verilog
    add_file $filename
    lappend files_verilog $filename
}

set files_vhdl [list]
proc add_file_vhd { filename } {
    global files_vhdl
    add_file $filename
    lappend files_vhdl $filename
}

set file_cst ""
proc add_file_cst { filename } {
    global file_cst
    add_file $filename
    set file_cst $filename
}

set file_sdc ""
proc add_file_sdc { filename } {
    global file_sdc
    add_file $filename
    set file_sdc $filename
}

set files_other [list]
proc add_file_other { filename } {
    global files_other
    add_file $filename
    lappend files_other $filename
}

set gprj_options [list]
proc set_option_int { name value } {
    global gprj_options
    lappend gprj_options [list $name $value]
    set_option $name $value
}

# we cannot pass parameters into the tcl script invoked by
# the gprj/ide build process. Thus custom wrapper scripts
# are written for each variant. This is the script that is
# being referenced in the json via option TclPre
proc write_xml_updater { board xml_enable } {
    puts "NOTE Creating \"scripts/update_xml_${board}.tcl\""
    set f [open "scripts/update_xml_${board}.tcl" w]
    puts $f "set config \"atarist\""
    puts $f "set board \"$board\""
    puts -nonewline $f "set xml_enable \[list"
    foreach str $xml_enable {
        puts -nonewline $f " \"$str\""
    }
    puts $f "\]"
    puts $f "cd .."
    puts $f "source ./scripts/update_xml.tcl"
    close $f
}

# impl/atarist_process_config.json 
proc write_process_json { board } {
    global gprj_options

    # The xxx_process_config.json file contains very similar information
    # to the build.tcl although in a very different syntax. This table
    # tries to convert from tcl to json variant
    
    set table [list]
    lappend table [list "-output_base_name"  "OUTPUT_BASE_NAME" "str"] 
    lappend table [list "-use_mspi_as_gpio"  "MSPI"  "bool"] 
    lappend table [list "-use_sspi_as_gpio"  "SSPI"  "bool"] 
    lappend table [list "-use_jtag_as_gpio"  "JTAG"  "bool"]
    lappend table [list "-use_done_as_gpio"  "DONE"  "bool"]
    lappend table [list "-use_i2c_as_gpio"   "I2C"   "bool"]
    lappend table [list "-use_ready_as_gpio" "READY" "bool"]
    # the possible loading speed values inside the json are somewhat odd. So we only support a few of them ...
    lappend table [list "-loading_rate"      "DOWNLOAD_SPEED"  [list [list "25.0" "250/10" ] [list "70.0" "210/3" ]] ] 
    lappend table [list "-synthesis_tool"    "Synthesize_tool" [list [list "gowinsynthesis" "GowinSyn" ]] ] 
    lappend table [list "-verilog_std"       "Verilog_Standard"  [list [list "sysv2017" "Vlg_Std_Sysv2017" ]] ]
    lappend table [list "-top_module"        "TopModule"  "str" ]
    lappend table [list "-cst_warn_to_error" "Promote_Physical_Constraint_Warning_to_Error" "bool" ]
    lappend table [list "-multi_boot"        "Multi_Boot" "bool" ]
    lappend table [list "-mspi_jump"         "MSPI_JUMP" "bool" ]
    lappend table [list "-use_cpu_as_gpio"   "CPU" "bool" ]
    lappend table [list "-place_option"      "Place_Option" "str" ]
    lappend table [list "-convert_sdp32_36_to_sdp16_18" "Convert_SDP32_36_to_SDP16_18" "bool"]
    lappend table [list "-route_option"      "Route_Option" "str" ]

    puts "NOTE Creating \"gowin_prj/impl/atarist_${board}_process_config.json\""
    set f [open "gowin_prj/impl/atarist_${board}_process_config.json" w]
    puts $f "{"

    # the "Verion" (sic!) is needed
    puts $f "    \"Process_Configuration_Verion\": \"1.0\","
    
    foreach option $gprj_options {
	set name [lindex $option 0]
	set value [lindex $option 1]

	# puts "OPTION $name $value "
	set ok 0
	foreach t $table {
	    if { $name == [lindex $t 0] } {
		set ok 1		
		set json_name [lindex $t 1]
		if { $json_name == "" } {		    
		    puts "WARN generate process config json: ignored option $name"
		} else {
		    set type [lindex $t 2]
		    
		    if {  [string index $type 0] == "\{" } {
			# search for value in list
			set result ""
			foreach s $type {
			    if { $value == [lindex $s 0] } {
				set result [lindex $s 1]
			    }
			}
			
			if { $result == "" } {
			    puts "ERROR Unknown value $name $value"
			    exit 1
			}
			
			# we have the translated value
			puts $f "    \"${json_name}\": \"$result\","
			
		    } elseif { $type == "str" } {	    
			puts $f "    \"${json_name}\": \"$value\","
		    } elseif { $type == "bool" } {
			set bool_str "false"
		    if { $value } {
			set bool_str "true"
		    }
			puts $f "    \"${json_name}\": $bool_str,"
		    } else {
			puts "What's this???"
			exit -1
		    }
		}
	    }
	}

	if { ! $ok } {
	    puts "ERROR Unknown entry $name"
	    exit 1
	}	    
	
    }    
    puts $f "    \"TclPre\": \"../scripts/update_xml_${board}.tcl\""
    
    puts $f "}"
    close $f
}

proc write_gprj { board } {
    global device
    global files_verilog
    global files_vhdl
    global files_other
    global file_cst
    global file_sdc
    
    puts "NOTE Creating \"gowin_prj/atarist_${board}.gprj\""
    set f [open "gowin_prj/atarist_${board}.gprj" w]
    puts $f "<?xml version=\"1\" encoding=\"UTF-8\"?>"
    puts $f "<!DOCTYPE gowin-fpga-project>"
    puts $f "<Project>"
    puts $f "    <Template>FPGA</Template>"
    puts $f "    <Version>5</Version>"
    set name [lindex $device 0]
    set pn [lindex $device 1]
    set desc [lindex $device 2]    
    puts $f "    <Device name=\"$name\" pn=\"$pn\">$desc</Device>"
    puts $f "    <FileList>"

    foreach filename $files_verilog {
	puts $f "       <File path=\"../$filename\" type=\"file.verilog\" enable=\"1\"/>"	
    }
    
    foreach filename $files_vhdl {
	puts $f "       <File path=\"../$filename\" type=\"file.vhdl\" enable=\"1\"/>"	
    }
    
    foreach filename $files_other {
	puts $f "       <File path=\"../$filename\" type=\"file.other\" enable=\"1\"/>"	
    }
    
    puts $f "       <File path=\"../$file_cst\" type=\"file.cst\" enable=\"1\"/>"	
    puts $f "       <File path=\"../$file_sdc\" type=\"file.sdc\" enable=\"1\"/>"	
    
    puts $f "    </FileList>"
    puts $f "</Project>"
    
    close $f
}

# ------------------------------------------------------------
# ------------------------------------------------------------

# process $dev
if {$dev eq "nano20k"} {
    # Tang Nano 20k
    puts "Building for Tang Nano 20k"
    set_device_info "GW2AR-LV18QN88C8/I7" "C" "GW2AR-18C" "gw2ar18c-000"

    # we use more than one cst and sdc files, so add them
    # to the lists to be concatenated later
    lappend cst tang/nano20k/common.cst
    lappend sdc tang/nano20k/common.sdc

    # board is used in amiga.xml to enable/disable stuff
    set board "tang_nano20k"

    # six inverted (active low) leds
    lappend defines "LEDS 6"
    lappend defines "LEDS_N"
    lappend defines "ENABLE_WS2812"

    # sdram config
    lappend defines "SDRAM_CKE"
    lappend defines "SDRAM_DATA_WIDTH 32"
    lappend defines "SDRAM_RAS_WIDTH 11"
    lappend defines "SDRAM_CAS_WIDTH 8"
    
    # there's an internal bl616 on this board
    lappend defines "INTERNAL_COMPANION"
    
    set dev_path "tang/nano20k"
    # ====================== parse options =============================
	
    # LCD option
    if {[lsearch -exact $options "lcd"] >= 0} {
	set options [lsearch -inline -all -not -exact $options "lcd"]
	puts "Building LCD variant"
	append board "_lcd"

	# On tang nano 20k, the lcd interface and the hdmi interface overlap
	# and cannot be used at the same time. Also the db09, midi and companion pins are
	# not available and the internal bl616 has to be used
	lappend defines "ENABLE_LCD"
	lappend defines "LCD_R 5"
	lappend defines "LCD_G 6"
	lappend defines "LCD_B 5"
	lappend defines "LCD_HS"
	lappend defines "LCD_VS"

	# also enable the audio amplifier
	lappend defines "ENABLE_I2S"
	
	lappend cst tang/nano20k/lcd.cst
	lappend sdc tang/nano20k/lcd.sdc
    } else {
	puts "Building HDMI variant"
	
	lappend defines "ENABLE_HDMI"

	lappend defines "EXTERNAL_COMPANION"
	lappend defines "ENABLE_DB9A" "ENABLE_DB9B"
	lappend defines	"ENABLE_MIDI"
	lappend defines	"ENABLE_BL616_MON"

	# on nano20k only non-lcd cores can use hdmi
	lappend cst tang/nano20k/hdmi.cst
	lappend sdc tang/nano20k/hdmi.sdc
    }
} elseif {$dev eq "gw5a_25"} {
    set board "mistle_gw5a_25"
    set_device_info "GW5A-LV25LQ144C1/I0" "" "GW5A-25A" "gw5a25a-036"

    # six inverted (active low) leds
    lappend defines "LEDS 6"
    lappend defines "LEDS_N"
    lappend defines "ENABLE_WS2812"

    # user (menu) button is active low
    lappend defines "USER_N"

    lappend defines "ENABLE_MIDI"

    # sdram config
    lappend defines "SDRAM_DATA_WIDTH 16"
    lappend defines "SDRAM_RAS_WIDTH 13"
    lappend defines "SDRAM_CAS_WIDTH 9"
    
    # there's no internal bl616 on this board
    lappend defines "EXTERNAL_COMPANION"

    # this board has two physical db9 ports
    lappend defines "ENABLE_DB9A" "ENABLE_DB9B"

    lappend defines "ENABLE_HDMI"

    lappend defines "ENABLE_EXT"

    lappend sdc mistle/gw5a_25/common.sdc
    lappend cst mistle/gw5a_25/common.cst
    
    set dev_path "mistle/gw5a_25"
 } else {
    puts "Error, unknown device $dev"
    exit 1
}

# set the core name to include the variant built
set_option_int -output_base_name atarist_${board}

# process the xml config

# some defines set previously affect the menu and thus the
# amiga.xml. These are built into the variable xml_enable
# and being read by the update_xml.tcl script
set xml_enable [list]
foreach define $defines {
    set prefix [string range $define 0 [expr {[string first "_" $define] - 1}]]
    set rest [string range $define [expr {[string first _ $define] + 1}] end]
    if { $prefix == "ENABLE" } {
	lappend xml_enable $rest
    }
}

source scripts/update_xml.tcl

# round value up to multiple of 512 to avoid changes in the config_xxx.vh for
# every tiny change in the xml
set gzip_len [expr {(($gzip_len + 511) / 512) * 512}]

# the actual length of the gzipped data should now be in gzip_len
lappend defines "XML_GZIP_LEN $gzip_len"

# create config file from defines and include it
if {[llength $defines] > 0} {
    puts -nonewline "NOTE : defines used:"
    
    set config_vh [open "$dev_path/config_$board.vh" w]
    puts $config_vh "// config.vh for $board, auto generated, do not edit"
    foreach define $defines {
	puts -nonewline " '$define'"
	puts $config_vh "`define $define"
    }
    close $config_vh    
    add_file_v $dev_path/config_$board.vh
    puts ""
}

if {$dev eq "nano20k"} {

    # files common to all nano20k variants
    add_file_v tang/nano20k/atariclks.v
    add_file_v top.sv

    add_file_v tang/nano20k/flash_dspi.v
    add_file_v tang/nano20k/gowin_dpb/fdc_dpram.v
    add_file_v tang/nano20k/gowin_dpb/sector_dpram.v
    add_file_v tang/nano20k/gowin_rpll/flash_pll.v

    if {[lsearch -exact $defines "ENABLE_LCD"] >= 0} {
	add_file_v tang/nano20k/gowin_rpll/pll_32m.v
    } else {
	add_file_v tang/nano20k/gowin_clkdiv/gowin_clkdiv.v
	add_file_v tang/nano20k/gowin_rpll/pll_160m.v
    }
    
    # make these generic
    add_file_v tang/nano20k/sdram.v
    add_file_v tang/nano20k/video.v
    add_file_v tang/nano20k/video2hdmi.v


    set_option_int -use_mspi_as_gpio 1
    set_option_int -use_sspi_as_gpio 1
    set_option_int -use_jtag_as_gpio 0
    set_option_int -loading_rate 25.000

    # needed to meet timing, esp. on the half cycle paths into the gstmcu
    set_option_int -place_option 2
    set_option_int -route_option 1
} elseif {$dev eq "gw5a_25"} {
    add_file_v mistle/gw5a_25/atariclks.v
    add_file_v top.sv

    add_file_v tang/primer25k/flash_dspi.v
    add_file_v tang/primer25k/gowin_dpb/fdc_dpram.v
    add_file_v tang/primer25k/gowin_dpb/sector_dpram.v
    add_file_v tang/primer25k/gowin_pll/pll_160m.v
    add_file_v tang/primer25k/gowin_pll/pll_160m_mod.v
    add_file_v tang/primer25k/pll_init.v
    add_file_v tang/primer25k/sdram.v

    add_file_v tang/nano20k/video.v
    add_file_v tang/nano20k/video2hdmi.v

    set_option_int -synthesis_tool gowinsynthesis
    set_option_int -verilog_std sysv2017
    set_option_int -top_module top
    set_option_int -use_mspi_as_gpio 1
    set_option_int -use_sspi_as_gpio 1
    set_option_int -use_cpu_as_gpio 1
    set_option_int -loading_rate 70.000
    # needed to meet timing
    set_option_int -place_option 2
    set_option_int -route_option 1
}

# files common to all variants
add_file_v misterynano.sv
add_file_v atarist/acia.v
add_file_v atarist/acsi.v
add_file_v atarist/dma.v
add_file_v atarist/io_fifo.v
add_file_v atarist/mfp.v
add_file_v atarist/mfp_hbit16.v
add_file_v atarist/mfp_srff16.v
add_file_v atarist/mfp_timer.v
add_file_v atarist/stBlitter.sv
add_file_v atarist/atarist.v
add_file_v atarist/mste_cache.v
add_file_v atarist/ste_joypad.v
add_file_v atarist/cubase2_dongle.v
add_file_v atarist/cubase3_dongle.v
add_file_v fdc1772/fdc1772.v
add_file_v fdc1772/floppy.v
add_file_v gstmcu/hdl/clockgen.v
add_file_v gstmcu/hdl/gstmcu.v
add_file_v gstmcu/hdl/gstshifter.v
add_file_v gstmcu/hdl/hdegen.v
add_file_v gstmcu/hdl/hsyncgen.v
add_file_v gstmcu/hdl/latch.v
add_file_v gstmcu/hdl/mcucontrol.v
add_file_v gstmcu/hdl/modules.v
add_file_v gstmcu/hdl/register.v
add_file_v gstmcu/hdl/shifter_video.v
add_file_v gstmcu/hdl/sndcnt.v
add_file_v gstmcu/hdl/vdegen.v
add_file_v gstmcu/hdl/vidcnt.v
add_file_v gstmcu/hdl/vsyncgen.v

add_file_v ikbd/hd63701/HD63701.v
add_file_v ikbd/hd63701/HD63701_ALU.v
add_file_v ikbd/hd63701/HD63701_CORE.v
add_file_v ikbd/hd63701/HD63701_EXEC.v
add_file_v ikbd/hd63701/HD63701_MCODE.i
add_file_v ikbd/hd63701/HD63701_MCROM.v
add_file_v ikbd/hd63701/HD63701_SEQ.v
add_file_v ikbd/hd63701/HD63701_defs.i
add_file_v ikbd/ikbd.sv
add_file_v ikbd/rom/MCU_BIROM.v
add_file_v jt49/filter/jt49_dcrm.v
add_file_v jt49/filter/jt49_dcrm2.v
add_file_v jt49/filter/jt49_dly.v
add_file_v jt49/filter/jt49_mave.v
add_file_v jt49/jt49.v
add_file_v jt49/jt49_bus.v
add_file_v jt49/jt49_cen.v
add_file_v jt49/jt49_div.v
add_file_v jt49/jt49_eg.v
add_file_v jt49/jt49_exp.v
add_file_v jt49/jt49_noise.v
add_file_v misc/hid.v
add_file_v misc/lmc1992.v
add_file_v misc/mcu_spi.v
add_file_v misc/osd_u8g2.v
add_file_v misc/scandoubler.v
add_file_v misc/sd_card.v
add_file_v misc/sd_rw.v
add_file_v misc/sdcmd_ctrl.v
add_file_v misc/sysctrl.v
add_file_v misc/video_analyzer.v
add_file_v misc/atarist_keymap.v
add_file_other ikbd/rom/ikbd.hex
add_file_other misc/atarist_xml.hex

# only for cores including the fx68k
if {[lsearch -exact $defines "ENABLE_FX68K"] >= 0} {
    add_file_v fx68k/fx68k.sv
    add_file_v fx68k/fx68kAlu.sv
    add_file_v fx68k/uaddrPla.sv
    add_file_other fx68k/microrom.mem
    add_file_other fx68k/nanorom.mem
}
    
# include hdmi parts unless HDMI is disabled
if {[lsearch -exact $defines "ENABLE_HDMI"] >= 0} {
    add_file_v hdmi/audio_clock_regeneration_packet.sv
    add_file_v hdmi/audio_info_frame.sv
    add_file_v hdmi/audio_sample_packet.sv
    add_file_v hdmi/auxiliary_video_information_info_frame.sv
    add_file_v hdmi/hdmi.sv
    add_file_v hdmi/packet_assembler.sv
    add_file_v hdmi/packet_picker.sv
    add_file_v hdmi/serializer.sv
    add_file_v hdmi/source_product_description_info_frame.sv
    add_file_v hdmi/tmds_channel.sv
}

# include ws2812 if it's enabled
if {[lsearch -exact $defines "ENABLE_WS2812"] >= 0} {
    add_file_v misc/ws2812.v
}

# if cst list is not empty, then create one file from
# this and add the result
if {[llength $cst] > 0} {
    puts "NOTE Creating \"$dev_path/atarist_$board.cst\""
    
    set outfile [open "$dev_path/atarist_$board.cst" w]
    puts $outfile "// do not edit, auto generated from:"
    foreach file $cst {
	puts $outfile "// $file"
    }
    puts $outfile ""
    foreach file $cst {
	set sourcefile [open $file r]
	chan copy $sourcefile $outfile
	close $sourcefile
    }
    close $outfile
    add_file_cst $dev_path/atarist_$board.cst
}

# if sdc list is not empty, then create one file from
# this and add the result
if {[llength $sdc] > 0} {
    puts "NOTE Creating \"$dev_path/atarist_$board.sdc\""
    
    set outfile [open "$dev_path/atarist_$board.sdc" w]
    puts $outfile "// do not edit, auto generated from:"
    foreach file $sdc {
	puts $outfile "// $file"
    }
    puts $outfile ""
    foreach file $sdc {
	set sourcefile [open $file r]
	chan copy $sourcefile $outfile
	close $sourcefile
    }
    close $outfile
    add_file_sdc $dev_path/atarist_$board.sdc
}

# options common to all variants
set_option_int -synthesis_tool gowinsynthesis
set_option_int -verilog_std sysv2017
set_option_int -top_module top
set_option_int -cst_warn_to_error 1
set_option_int -multi_boot 0
set_option_int -mspi_jump 0

# check if we have unparsed options and complain if so
if { [llength $options] != 0 } {    
    # if only the nosyn option remains, that's fine
    if { [llength $options] != 1 || [lsearch -exact $options "nosyn"] < 0} {    
	puts "ERROR Unprocessed options $options"
	exit -1
    }
}

# (re-)generate the gprj files for IDE builds
write_gprj $board
write_process_json $board
write_xml_updater $board $xml_enable

# run synthesis unless option "nosyn" was given
if {[lsearch -exact $options "nosyn"] < 0} {
    run all

    puts "NOTE built atarist_${board}"
}
