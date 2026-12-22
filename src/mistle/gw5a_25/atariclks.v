module atariclks (
        // System clocks
        input  clk_in,
        output clk_32m,
        output clk_flash,
        output clk_sdram,
        output clk_mspi,

	output locked,

	// video clocks
	output clk_hdmi,
	output clk_pixel
);

`define PIXEL_CLOCK 31_666_666

pll_160m pll_hdmi (
               .clkout0(clk_hdmi),           // 158.333 MHz
               .clkout1(clk_pixel),          // 31.66 MHz
               .clkout2(clk_sdram),          // 31.66 MHz, shifted by 337,5°
               .clkout3(clk_flash),          // 95 MHz
               .clkout4(clk_mspi),           // 95 MHz, shifted by 22,5°
               .lock(locked),
               .clkin(clk_in),
               .reset(1'b0),
               .mdclk(clk_in) 
       );
   
assign clk_32m = clk_pixel;   
   
endmodule

