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
