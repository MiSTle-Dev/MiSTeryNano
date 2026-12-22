// do not edit, auto generated from:
// tang/nano20k/common.sdc
// tang/nano20k/hdmi.sdc

create_clock -name clk_spi -period 10 -waveform {0 5} [get_pins {clks/pll_flash/rpll_inst/CLKOUTP}] -add
create_clock -name clk_osc -period 37 -waveform {0 18} [get_ports {clk}] -add

// the flash controller's clock (27 MHz * 26 / 7). clk_spi above is only the
// clock output to the flash. The flash controller and the system cross between
// the two clocks by design (see flash_dspi.v and atarist.v).
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 26 -divide_by 7 [get_pins {clks/pll_flash/rpll_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_flash}] -group [get_clocks {clk_32 clk_32n}]
create_clock -name clk_hdmi -period 6.25 -waveform {0 3.125} [get_pins {clks/pll_hdmi/rpll_inst/CLKOUT}] -add

// the 32 MHz system clock is the HDMI clock divided by 5 (clk_div_5). It used to be
// declared on the output port O_sdram_clk, which left the real clock to an
// auto-generated one and produced bogus 0.25 ns crossings between the two.
create_generated_clock -name clk_32 -source [get_pins {clks/pll_hdmi/rpll_inst/CLKOUT}] -divide_by 5 [get_pins {clks/clk_div_5/clkdiv_inst/CLKOUT}]

// the inverted system clock (sdram clock output, also used by falling edge registers)
create_generated_clock -name clk_32n -source [get_pins {clks/clk_div_5/clkdiv_inst/CLKOUT}] -master_clock clk_32 -divide_by 1 -invert [get_ports {O_sdram_clk}]

// The hdmi audio sample words cross from the 48kHz audio clock into the pixel
// clock domain through a toggle handshake: the data is written a full audio
// period (~10us) before the synchronized toggle releases the capture, so the
// single cycle relationship the analyzer assumes here is meaningless. Left
// unconstrained the path is only met by lucky placement, and when it is not
// the captured sample words pick up wrong bits - audible as noisy samples.
set_false_path -from [get_regs {*packet_picker/audio_sample_word_transfer*}] -to [get_regs {*packet_picker/audio_sample_word_buffer*}]
