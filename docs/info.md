## How it works

`tt_um_jack065_sg_flag` renders a 640×480 @ 60 Hz TinyVGA animation of the Singapore flag (crescent moon and 5 stars) anchored to a cylindrical flagpole.

- **Gusty Dual-Wave Wind:** Combines a primary horizontal wave and a diagonal secondary ripple modulated by a 16-bit LFSR random-walk gust amplitude (`phase1`, `phase2`, `gust_amp`).
- **Flagpole Pivot:** Uses a concave 1-pixel-resolution envelope starting at `0` at `h_count = 128` so the hoist edge stays pinned to the flagpole.
- **3D Cloth Shading & Ground Shadow:** Computes cosine surface-slope lighting with 4×4 ordered Bayer dithering, subtle UV fold warping, hoist contact shadow, and a live waving shadow cast onto the grass ground plane.

## How to test

1. Connect a TinyVGA Pmod to `uo_out` and drive `clk` at `25.175 MHz` (reset with `rst_n`).
2. Set `ui_in[1:0]` for wind speed (`00` = Off, `01` = Light, `10` = Moderate, `11` = Strong).
3. Set `ui_in[2] = 1` to enable 3D wave displacement, cloth shading, and ground shadow.
4. Set `ui_in[3] = 1` to display the cylindrical flagpole, gold finial, and hoist contact shadow.

## External hardware

- TinyVGA Pmod on `uo_out[7:0]`
- VGA monitor
