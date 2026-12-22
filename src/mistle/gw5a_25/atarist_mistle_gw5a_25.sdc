// do not edit, auto generated from:
// mistle/gw5a_25/common.sdc

//Copyright (C)2014-2023 GOWIN Semiconductor Corporation.
//All rights reserved.
//File Title: Timing Constraints file
//GOWIN Version: 1.9.9 Beta-4
//Created Time: 2023-09-22 09:53:28
create_clock -name clk_hdmi -period 6.25 -waveform {0 3.125} [get_nets {video2hdmi/clk_pixel_x5}] -add
create_clock -name clk_spi -period 10 -waveform {0 5} [get_ports {mspi_clk}] -add
create_clock -name clk_osc -period 20 -waveform {0 10} [get_ports {clk}] -add
create_clock -name clk_32 -period 31 -waveform {0 15} [get_ports {O_sdram_clk}] -add

// The SPI interface to the companion hands bytes over with a toggle that is
// synchronized into the system clock. The data is stable by then (see mcu_spi.v).
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_data_in_readyD*}]
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_target*}]
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_in_data*}]
set_false_path -to [get_regs {misterynano/mcu/spi_io_dout*}]

// The keyboard cpu runs at 2 MHz. Its sequencer and microcode rom are updated with EN, the execution
// unit takes the results over with EN2 16 clocks later (see ikbd.sv).
// (in get_pins * only matches within one level of the hierarchy)
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/r*/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcside*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/opcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/r*/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcside*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/opcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3

// 48kHz audio clock, generated from the pixel clock. The audio is held stable
// around its rising edge (see video2hdmi.v)
create_clock -name clk_audio -period 20833 -waveform {0 10416} [get_pins {video2hdmi/clk_audio_s0/Q}] -add
set_false_path -from [get_regs {video2hdmi/audio_hold*}] -to [get_regs {*packet_picker/audio_sample_word_transfer*}]

// The pll init logic runs from the 50 MHz clock, its lock output only
// goes to the reset synchronizer in top.sv
set_false_path -from [get_regs {clks/pll_hdmi/u_pll_init/rLockOut*}]

// the 31.67 MHz system clock and the 95 MHz flash clock (50 MHz * 19 / 30 and * 19 / 10)
create_generated_clock -name clk_sys -source [get_ports {clk}] -master_clock clk_osc -multiply_by 19 -divide_by 30 [get_pins {clks/pll_hdmi/u_pll/PLLA_inst/CLKOUT1}]
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 19 -divide_by 10 [get_pins {clks/pll_hdmi/u_pll/PLLA_inst/CLKOUT3}]

// The flash controller synchronizes the request, and the data is taken over a fixed
// time later: ROM16_WAIT = 10 system clocks (315.8ns, see atarist.v). The read itself
// takes 26 flash clocks (273.7ns), which leaves two flash clocks for each direction.
set_multicycle_path -from [get_clocks {clk_sys}] -to [get_clocks {clk_flash}] -setup -end 2
set_multicycle_path -from [get_clocks {clk_sys}] -to [get_clocks {clk_flash}] -hold -end 1
set_multicycle_path -from [get_clocks {clk_flash}] -to [get_clocks {clk_sys}] -setup -start 2
set_multicycle_path -from [get_clocks {clk_flash}] -to [get_clocks {clk_sys}] -hold -start 1
