`default_nettype none

module tt_um_jack065_sg_flag (
    input  wire [7:0] ui_in,    // (DIP switches)
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,   
    output wire [7:0] uio_out,  
    output wire [7:0] uio_oe, 
    input  wire       ena,  
    input  wire       clk,      
    input  wire       rst_n    
);

    assign uio_out = 8'b0;
    assign uio_oe  = 8'b0;

    reg [9:0] h_count;
    reg [9:0] v_count;

    wire h_end = (h_count == 10'd799);
    wire v_end = (v_count == 10'd524);

    always @(posedge clk) begin
        if (!rst_n) begin
            h_count <= 10'd0;
            v_count <= 10'd0;
        end else begin
            if (h_end) begin
                h_count <= 10'd0;
                if (v_end)
                    v_count <= 10'd0;
                else
                    v_count <= v_count + 10'd1;
            end else begin
                h_count <= h_count + 10'd1;
            end
        end
    end

    wire hsync   = ~((h_count >= 10'd656) && (h_count < 10'd752));
    wire vsync   = ~((v_count >= 10'd490) && (v_count < 10'd492));
    wire visible = (h_count < 10'd640) && (v_count < 10'd480);

    // -------------------------------------------------------------------------
    // DIP Switch Controls & Animation Phase Counter
    // -------------------------------------------------------------------------
    wire [1:0] wind_mode = ui_in[1:0]; // 00=Off, 01=Light, 10=Med, 11=Strong
    wire       enable_3d = ui_in[2];   // 1=3D wave & fold lighting
    wire       show_pole = ui_in[3];   // 1=Show flagpole

    reg [7:0] phase;
    wire frame_tick = (h_count == 10'd0) && (v_count == 10'd480);

    always @(posedge clk) begin
        if (!rst_n) begin
            phase <= 8'd0;
        end else if (frame_tick) begin
            case (wind_mode)
                2'b00: phase <= phase;            // No wind: freeze phase
                2'b01: phase <= phase + 8'd2;     // Light breeze
                2'b10: phase <= phase + 8'd5;     // Moderate wind
                2'b11: phase <= phase + 8'd9;     // Strong wind
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 3D Smooth Sine Cloth Wave & Projection
    // -------------------------------------------------------------------------
    // Flag world dimensions:
    //   X (width)  : 384 units (u in [0..383], aspect ratio 3)
    //   Y (height) : 256 units (v in [0..255], aspect ratio 2 -> 384:256 = 3:2)
    //   Anchored at flagpole x_screen = 128, top y_screen = 112.
    wire signed [10:0] sx = $signed({1'b0, h_count}) - 11'sd128;
    wire signed [10:0] sy = $signed({1'b0, v_count}) - 11'sd112;

    // 256-pixel wavelength -> 1.5 smooth sine waves across the 384-pixel flag
    wire [7:0] wave_angle = sx[7:0] - phase;
    wire [5:0] sin_idx    = wave_angle[6] ? ~wave_angle[5:0] : wave_angle[5:0];

    reg [5:0] sin_mag;
    always @(*) begin
        case (sin_idx)
            6'd0:  sin_mag = 6'd0;  6'd1:  sin_mag = 6'd2;  6'd2:  sin_mag = 6'd3;  6'd3:  sin_mag = 6'd5;
            6'd4:  sin_mag = 6'd6;  6'd5:  sin_mag = 6'd8;  6'd6:  sin_mag = 6'd9;  6'd7:  sin_mag = 6'd11;
            6'd8:  sin_mag = 6'd12; 6'd9:  sin_mag = 6'd14; 6'd10: sin_mag = 6'd16; 6'd11: sin_mag = 6'd17;
            6'd12: sin_mag = 6'd19; 6'd13: sin_mag = 6'd20; 6'd14: sin_mag = 6'd22; 6'd15: sin_mag = 6'd23;
            6'd16: sin_mag = 6'd24; 6'd17: sin_mag = 6'd26; 6'd18: sin_mag = 6'd27; 6'd19: sin_mag = 6'd29;
            6'd20: sin_mag = 6'd30; 6'd21: sin_mag = 6'd32; 6'd22: sin_mag = 6'd33; 6'd23: sin_mag = 6'd34;
            6'd24: sin_mag = 6'd35; 6'd25: sin_mag = 6'd37; 6'd26: sin_mag = 6'd38; 6'd27: sin_mag = 6'd39;
            6'd28: sin_mag = 6'd40; 6'd29: sin_mag = 6'd42; 6'd30: sin_mag = 6'd43; 6'd31: sin_mag = 6'd44;
            6'd32: sin_mag = 6'd45; 6'd33: sin_mag = 6'd46; 6'd34: sin_mag = 6'd47; 6'd35: sin_mag = 6'd48;
            6'd36: sin_mag = 6'd49; 6'd37: sin_mag = 6'd50; 6'd38: sin_mag = 6'd51; 6'd39: sin_mag = 6'd52;
            6'd40: sin_mag = 6'd53; 6'd41: sin_mag = 6'd54; 6'd42: sin_mag = 6'd55; 6'd43: sin_mag = 6'd55;
            6'd44: sin_mag = 6'd56; 6'd45: sin_mag = 6'd57; 6'd46: sin_mag = 6'd57; 6'd47: sin_mag = 6'd58;
            6'd48: sin_mag = 6'd59; 6'd49: sin_mag = 6'd59; 6'd50: sin_mag = 6'd60; 6'd51: sin_mag = 6'd60;
            6'd52: sin_mag = 6'd61; 6'd53: sin_mag = 6'd61; 6'd54: sin_mag = 6'd61; 6'd55: sin_mag = 6'd62;
            6'd56: sin_mag = 6'd62; 6'd57: sin_mag = 6'd62; 6'd58: sin_mag = 6'd63; 6'd59: sin_mag = 6'd63;
            6'd60: sin_mag = 6'd63; 6'd61: sin_mag = 6'd63; 6'd62: sin_mag = 6'd63; 6'd63: sin_mag = 6'd63;
        endcase
    end

    wire signed [6:0] sin_val = wave_angle[7] ? -$signed({1'b0, sin_mag}) : $signed({1'b0, sin_mag});

    // Per-pixel smooth distance envelope: 0 at flagpole, 384 at fly edge (no 8px steps)
    wire [8:0] env = (sx < 11'sd0)    ? 9'd0   :
                     (sx >= 11'sd384) ? 9'd384 : sx[8:0];

    // Full-width signed product: [-63..63] * [0..384] = [-24192..24192] (fits in 16b signed)
    wire signed [15:0] sin_ext = {{9{sin_val[6]}}, sin_val};
    wire signed [15:0] env_ext = {7'b0, env};
    wire signed [15:0] raw_z   = sin_ext * env_ext;

    // Apply wind speed attenuation (max amplitude: Light ±11px, Med ±23px, Strong ±47px)
    wire signed [15:0] z_scaled = (!enable_3d || wind_mode == 2'b00) ? 16'sd0 :
                                  (wind_mode == 2'b01) ? (raw_z >>> 11) :
                                  (wind_mode == 2'b10) ? (raw_z >>> 10) :
                                                         (raw_z >>> 9);

    // Uniform 11-bit signed displacement
    wire signed [10:0] z_disp  = z_scaled[10:0];
    wire signed [10:0] u_coord = sx + (z_disp >>> 2); // Subtle horizontal foreshortening
    wire signed [10:0] v_coord = sy + z_disp;         // Smooth vertical wave undulation

    // Check if pixel intersects the 384 x 256 flag bounds
    wire hit_flag = (u_coord >= 11'sd0) && (u_coord < 11'sd384) &&
                    (v_coord >= 11'sd0) && (v_coord < 11'sd256);

    // Check if pixel hits the vertical flagpole (x in [-10..-1], y >= -20)
    wire hit_pole = show_pole && (sx >= -11'sd10) && (sx < 11'sd0) && (sy >= -11'sd20);

    // -------------------------------------------------------------------------
    // Surface Normal Derivative & Fold Shading
    // -------------------------------------------------------------------------
    // Rising slope of sine wave (quadrants 0 & 3) faces the light
    wire fold_lit = (!enable_3d) || (wind_mode == 2'b00) || (env < 9'd24) || ~(wave_angle[7] ^ wave_angle[6]);

    wire [8:0] u = u_coord[8:0];
    wire [7:0] v = v_coord[7:0];

    // Top half (v < 128) is Red; Bottom half (v >= 128) is White
    wire is_top_half = (v < 8'd128);

    // --- A. Crescent Moon (CSG subtraction of two circles in canton) ---
    wire signed [9:0] dx1 = $signed({1'b0, u}) - 10'sd74;
    wire signed [9:0] dy1 = $signed({2'b0, v}) - 10'sd64;
    wire signed [9:0] dx2 = $signed({1'b0, u}) - 10'sd90;

    wire [17:0] d1_sq = (dx1 * dx1) + (dy1 * dy1);
    wire [17:0] d2_sq = (dx2 * dx2) + (dy1 * dy1);

    wire in_crescent = is_top_half && (d1_sq < 18'd2116) && (d2_sq >= 18'd1764);

    // --- B. Five Stars Arranged in a Pentagon ---
    wire in_star0, in_star1, in_star2, in_star3, in_star4;

    sg_star_eval star0 (.u(u), .v(v), .cx(9'd116), .cy(8'd38), .hit(in_star0));
    sg_star_eval star1 (.u(u), .v(v), .cx(9'd141), .cy(8'd56), .hit(in_star1));
    sg_star_eval star2 (.u(u), .v(v), .cx(9'd131), .cy(8'd85), .hit(in_star2));
    sg_star_eval star3 (.u(u), .v(v), .cx(9'd101), .cy(8'd85), .hit(in_star3));
    sg_star_eval star4 (.u(u), .v(v), .cx(9'd91),  .cy(8'd56), .hit(in_star4));

    wire in_any_star     = is_top_half && (in_star0 || in_star1 || in_star2 || in_star3 || in_star4);
    wire is_white_emblem = in_crescent || in_any_star;

    reg [1:0] r, g, b;

    always @(*) begin
        if (!visible) begin
            r = 2'b00; g = 2'b00; b = 2'b00;
        end else if (hit_flag) begin
            if (!is_top_half || is_white_emblem) begin
                r = fold_lit ? 2'b11 : 2'b10;
                g = fold_lit ? 2'b11 : 2'b10;
                b = fold_lit ? 2'b11 : 2'b10;
            end else begin
                r = fold_lit ? 2'b11 : 2'b10;
                g = 2'b00;
                b = 2'b00;
            end
        end else if (hit_pole) begin
            if (sx >= -11'sd7 && sx <= -11'sd5) begin
                r = 2'b11; g = 2'b11; b = 2'b11;
            end else begin
                r = 2'b01; g = 2'b01; b = 2'b01;
            end
        end else begin
            // Sky background gradient
            r = 2'b01;
            g = (v_count < 10'd240) ? 2'b10 : 2'b11;
            b = 2'b11;
        end
    end

    // TinyVGA Pmod standard pinout
    assign uo_out = {hsync, b[0], g[0], r[0], vsync, b[1], g[1], r[1]};

    // Sink unused bits to satisfy Verilator UNUSEDSIGNAL
    wire _unused = &{ena, ui_in[7:4], uio_in, z_scaled[15:11], 1'b0};

endmodule

// =============================================================================
// Compact 5-Pointed Star Evaluator (15x15 Bounding Box Bitmap)
// =============================================================================
module sg_star_eval (
    input  wire [8:0] u,
    input  wire [7:0] v,
    input  wire [8:0] cx,
    input  wire [7:0] cy,
    output reg        hit
);
    wire signed [9:0] dx = $signed({1'b0, u}) - $signed({1'b0, cx});
    wire signed [8:0] dy = $signed({1'b0, v}) - $signed({1'b0, cy});

    wire in_box = (dx >= -10'sd7) && (dx <= 10'sd7) &&
                  (dy >= -9'sd7)  && (dy <= 9'sd7);

    wire signed [8:0] dy_off = dy + 9'sd7;
    wire signed [9:0] dx_off = dx + 10'sd7;

    wire [3:0] row = dy_off[3:0];
    wire [3:0] col = dx_off[3:0];

    wire _unused_star = &{dy_off[8:4], dx_off[9:4], 1'b0};

    reg [14:0] star_row;
    always @(*) begin
        case (row)
            4'd0:  star_row = 15'b000000010000000;
            4'd1:  star_row = 15'b000000010000000;
            4'd2:  star_row = 15'b000000111000000;
            4'd3:  star_row = 15'b000000111000000;
            4'd4:  star_row = 15'b000001111100000;
            4'd5:  star_row = 15'b111111111111111;
            4'd6:  star_row = 15'b011111111111110;
            4'd7:  star_row = 15'b001111111111100;
            4'd8:  star_row = 15'b000111111111000;
            4'd9:  star_row = 15'b000111111111000;
            4'd10: star_row = 15'b001111101111100;
            4'd11: star_row = 15'b001110000011100;
            4'd12: star_row = 15'b011000000000110;
            4'd13: star_row = 15'b010000000000010;
            4'd14: star_row = 15'b000000000000000;
            default: star_row = 15'd0;
        endcase

        hit = in_box ? star_row[4'd14 - col] : 1'b0;
    end
endmodule
