// do not edit, auto generated from:
// tang/nano20k/common.sdc
// tang/nano20k/hdmi.sdc

create_clock -name clk_spi -period 10 -waveform {0 5} [get_pins {clks/pll_flash/rpll_inst/CLKOUTP}] -add
create_clock -name clk_osc -period 37 -waveform {0 18} [get_ports {clk}] -add

// the flash controller's clock (27 MHz * 26 / 7). clk_spi above is only the
// clock output to the flash. The flash controller and the system cross between
// the two clocks by design (see flash_dspi.v and atarist.v).
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 26 -divide_by 7 [get_pins {clks/pll_flash/rpll_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_flash}] -group [get_clocks {clk_32}]

// The SPI interface to the companion hands bytes over with a toggle that is
// synchronized into the system clock. The data is stable by then (see mcu_spi.v).
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_data_in_readyD*}]
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_target*}]
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_in_data*}]
set_false_path -from [get_clocks {clk_32}] -to [get_regs {misterynano/mcu/spi_io_dout*}]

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
create_clock -name clk_hdmi -period 6.25 -waveform {0 3.125} [get_pins {clks/pll_hdmi/rpll_inst/CLKOUT}] -add

// the 32 MHz system clock is the HDMI clock divided by 5 (clk_div_5). It used to be
// declared on the output port O_sdram_clk, which left the real clock to an
// auto-generated one and produced bogus 0.25 ns crossings between the two.
create_generated_clock -name clk_32 -source [get_pins {clks/pll_hdmi/rpll_inst/CLKOUT}] -divide_by 5 [get_pins {clks/clk_div_5/clkdiv_inst/CLKOUT}]

// The falling edge registers use the inverted clock input on clk_32. The inverted sdram
// clock has its own inverter (see atariclks.v) and doesn't clock any registers.

// The hdmi audio sample words cross from the 48kHz audio clock into the pixel
// clock domain through a toggle handshake: the data is written a full audio
// period (~10us) before the synchronized toggle releases the capture, so the
// single cycle relationship the analyzer assumes here is meaningless. Left
// unconstrained the path is only met by lucky placement, and when it is not
// the captured sample words pick up wrong bits - audible as noisy samples.
set_false_path -from [get_regs {*packet_picker/audio_sample_word_transfer*}] -to [get_regs {*packet_picker/audio_sample_word_buffer*}]

// 48kHz audio clock, generated from the pixel clock. The audio is held stable
// around its rising edge (see video2hdmi.v)
create_clock -name clk_audio -period 20833 -waveform {0 10416} [get_pins {video2hdmi/clk_audio_s0/Q}] -add
set_false_path -from [get_regs {video2hdmi/audio_hold*}] -to [get_regs {*packet_picker/audio_sample_word_transfer*}]

// spi_ext switches once from the internal to the external companion when that shows
// up for the first time (see top.sv) and is static from then on
set_false_path -from [get_regs {spi_ext*}]
