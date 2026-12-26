class_name AscentHud
extends CanvasLayer

signal settings_changed(next_settings: AscentSettings)
signal start_requested()
signal settings_open_requested(open: bool)
signal storm_toggle_requested()
signal chunk_debug_toggle_requested()
signal stage_fog_toggle_requested()
signal car_toggle_requested()
signal vehicle_model_cycle_requested()
signal rover_texture_toggle_requested()
signal terrain_lab_open_requested(open: bool)
signal stage_warp_requested(stage_num: int)



class AscentHudCanvas extends Control:
	var hud_visible: bool = false
	var time_sec: float = 0.0

	var elev_target: float = 0.0
	var elev_vis: float = 0.0
	var best_elev: float = 0.0

	var hp_target: float = 100.0
	var hp_vis: float = 100.0
	var max_hp: float = 100.0
	var hp_alpha: float = 0.0

	var left_stam_target: float = 100.0
	var left_stam_vis: float = 100.0
	var right_stam_target: float = 100.0
	var right_stam_vis: float = 100.0
	var left_grip_alpha: float = 0.0
	var right_grip_alpha: float = 0.0
	var show_left_grip: bool = false
	var show_right_grip: bool = false
	var left_planted: bool = false
	var right_planted: bool = false

	var in_range: bool = false
	var aim_anchor: bool = false
	var dev_fly: bool = false
	var surface_mat: String = "rock"

	var rope_active: bool = false
	var rope_loose: bool = false
	var rope_reel_scroll: float = 0.0
	var rope_reel_vis: float = 0.0
	var rope_alpha: float = 0.0
	var rope_belay: float = 6.0
	var rope_tension_target: float = 0.0
	var rope_tension_vis: float = 0.0
	var rope_planting: bool = false
	var rope_tugs: int = 0
	var rope_tug_needed: int = 2
	var rope_tug_anim: float = 0.0
	var rope_action_prog: float = 0.0

	var in_car: bool = false
	var player_speed_kmh: int = 0
	var player_speed_mps: float = 0.0
	var player_speed_vis: float = 0.0
	var car_speed_kmh: int = 0
	var car_speed_vis: float = 0.0
	var car_thruster: float = 1.0
	var car_thruster_vis: float = 1.0
	var car_thrusting: bool = false
	var car_turbo: bool = false
	var car_skim: bool = false
	var car_surge: bool = false
	var car_spiked: bool = false
	var car_spike_charge: float = 0.0
	var car_igniting: bool = false
	var car_lights: bool = false
	var car_airborne: bool = false


	var font_display: Font
	var font_mono: Font

	func _init() -> void:
		_build_fonts()

	func _build_fonts() -> void:
		var disp := SystemFont.new()
		disp.font_names = PackedStringArray(["Segoe UI", "Arial", "Liberation Sans", "DejaVu Sans"])
		disp.font_weight = 700
		font_display = disp

		var mono := SystemFont.new()
		mono.font_names = PackedStringArray(["Segoe UI", "Arial", "Liberation Sans", "DejaVu Sans"])
		mono.font_weight = 700
		font_mono = mono

	func _process(delta: float) -> void:
		if not hud_visible:
			return
		var dt: float = minf(0.05, delta)
		time_sec += dt
		var k: float = minf(1.0, 14.0 * dt)
		elev_vis = lerpf(elev_vis, elev_target, k)
		hp_vis = lerpf(hp_vis, hp_target, k)
		left_stam_vis = lerpf(left_stam_vis, left_stam_target, k)
		right_stam_vis = lerpf(right_stam_vis, right_stam_target, k)
		rope_tension_vis = lerpf(rope_tension_vis, rope_tension_target, k)
		rope_reel_vis = lerpf(rope_reel_vis, rope_reel_scroll, k)
		player_speed_vis = lerpf(player_speed_vis, float(player_speed_kmh), k)
		car_speed_vis = lerpf(car_speed_vis, float(car_speed_kmh), k)
		car_thruster_vis = lerpf(car_thruster_vis, car_thruster, minf(1.0, 18.0 * dt))

		var want_hp: float = 1.0 if (not dev_fly and hp_target < max_hp - 0.4) else 0.0
		hp_alpha = lerpf(hp_alpha, want_hp, minf(1.0, 9.0 * dt))
		left_grip_alpha = lerpf(left_grip_alpha, 1.0 if show_left_grip else 0.0, minf(1.0, 11.0 * dt))
		right_grip_alpha = lerpf(right_grip_alpha, 1.0 if show_right_grip else 0.0, minf(1.0, 11.0 * dt))
		rope_alpha = lerpf(rope_alpha, 1.0 if (rope_active and not rope_loose) else 0.0, minf(1.0, 10.0 * dt))
		queue_redraw()

	func _draw_text_shadow(font: Font, pos: Vector2, txt: String, fsize: int, col: Color) -> void:
		var shadow_col := Color(0.015, 0.02, 0.03, 0.86 * col.a)
		var outline_col := Color(0.015, 0.02, 0.03, 0.90 * col.a)
		draw_string(font, pos + Vector2(1.5, 2.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, shadow_col)
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 3, outline_col)
		draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

	func _draw_text_right(font: Font, right_x: float, pos_y: float, txt: String, fsize: int, col: Color) -> void:
		var sz: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		_draw_text_shadow(font, Vector2(right_x - sz.x, pos_y), txt, fsize, col)

	func _draw_text_center(font: Font, cx: float, pos_y: float, txt: String, fsize: int, col: Color) -> void:
		var sz: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		_draw_text_shadow(font, Vector2(cx - sz.x * 0.5, pos_y), txt, fsize, col)

	func _draw_taper_bar(rect: Rect2, ratio: float, fill_col: Color, alpha: float, flip_right: bool = false) -> void:
		var r_clamped: float = clampf(ratio, 0.0, 1.0)
		# Soft atmospheric ink track (no boxy container frame)
		draw_rect(Rect2(rect.position + Vector2(-1.0, -1.0), rect.size + Vector2(2.0, 2.0)), Color(0.03, 0.035, 0.045, 0.52 * alpha))
		draw_rect(rect, Color(0.11, 0.12, 0.14, 0.65 * alpha))
		if r_clamped > 0.005:
			var fill_w: float = rect.size.x * r_clamped
			var fx: float = (rect.end.x - fill_w) if flip_right else rect.position.x
			draw_rect(Rect2(fx, rect.position.y, fill_w, rect.size.y), Color(fill_col.r, fill_col.g, fill_col.b, alpha))
		draw_rect(rect, Color(0.85, 0.78, 0.65, 0.24 * alpha), false, 1.0)

	func _arm_fill_col(val: float, planted: bool) -> Color:
		if val < 24.0:
			return Color.html("#d9483e")
		if val < 50.0:
			return Color.html("#d48a3b")
		if planted:
			return Color.html("#79b8d4")
		return Color.html("#ebe3d3")

	func _draw() -> void:
		if not hud_visible:
			return
		var w: float = size.x
		var h: float = size.y
		var center := Vector2(w * 0.5, h * 0.5)

		if not in_car:
			_draw_clean_reticle(center)
		_draw_top_left_altimeter()
		_draw_bottom_center_status(center.x, h)

	func _draw_straight_arc_band(
		arc_center: Vector2,
		inner_r: float,
		outer_r: float,
		a_out_from: float,
		a_out_to: float,
		a_in_from: float,
		a_in_to: float,
		segs: int,
		fill_col: Color
	) -> void:
		if segs < 2:
			return
		var pts := PackedVector2Array()
		pts.resize((segs + 1) * 2)
		for i in segs + 1:
			var t: float = float(i) / float(segs)
			var ang_out: float = lerpf(a_out_from, a_out_to, t)
			var ang_in: float = lerpf(a_in_from, a_in_to, t)
			pts[i] = arc_center + Vector2(cos(ang_out), sin(ang_out)) * outer_r
			pts[(segs + 1) * 2 - 1 - i] = arc_center + Vector2(cos(ang_in), sin(ang_in)) * inner_r
		draw_colored_polygon(pts, fill_col)

	func _draw_straight_arc_outline(
		arc_center: Vector2,
		inner_r: float,
		outer_r: float,
		a_out_from: float,
		a_out_to: float,
		a_in_from: float,
		a_in_to: float,
		segs: int,
		line_col: Color,
		line_w: float
	) -> void:
		if segs < 2:
			return
		var outer_pts := PackedVector2Array()
		var inner_pts := PackedVector2Array()
		outer_pts.resize(segs + 1)
		inner_pts.resize(segs + 1)
		for i in segs + 1:
			var t: float = float(i) / float(segs)
			var ang_out: float = lerpf(a_out_from, a_out_to, t)
			var ang_in: float = lerpf(a_in_from, a_in_to, t)
			outer_pts[i] = arc_center + Vector2(cos(ang_out), sin(ang_out)) * outer_r
			inner_pts[i] = arc_center + Vector2(cos(ang_in), sin(ang_in)) * inner_r
		draw_polyline(outer_pts, line_col, line_w, true)
		draw_polyline(inner_pts, line_col, line_w, true)
		draw_line(inner_pts[0], outer_pts[0], line_col, line_w, true)
		draw_line(inner_pts[segs], outer_pts[segs], line_col, line_w, true)

	func _draw_clean_reticle(center: Vector2) -> void:
		# Single clean alpine center dot
		var halo := Color(0.02, 0.025, 0.035, 0.78)
		var dot_col: Color = Color.html("#e3a84f") if aim_anchor else Color(0.97, 0.95, 0.91, 0.96)
		draw_circle(center, 3.2, halo)
		draw_circle(center, 1.9, dot_col)

		# True-circle Left & Right semicircle gauges centered on the dot with straight vertical gap cuts
		var gap_half: float = 4.0
		var inner_r: float = 17.5
		var outer_r: float = 20.5
		var segs: int = 24
		var off_out: float = asin(clampf(gap_half / outer_r, 0.0, 0.95))
		var off_in: float = asin(clampf(gap_half / inner_r, 0.0, 0.95))

		if left_grip_alpha > 0.02:
			var l_ratio: float = clampf(left_stam_vis / 100.0, 0.0, 1.0)
			var l_out_from: float = PI * 0.5 + off_out
			var l_out_to: float = PI * 1.5 - off_out
			var l_in_from: float = PI * 0.5 + off_in
			var l_in_to: float = PI * 1.5 - off_in
			var l_col: Color = _arm_fill_col(left_stam_vis, left_planted)
			var l_border := Color(0.03, 0.04, 0.055, 0.85 * left_grip_alpha)
			var l_track := Color(0.11, 0.13, 0.17, 0.58 * left_grip_alpha)
			_draw_straight_arc_band(center, inner_r, outer_r, l_out_from, l_out_to, l_in_from, l_in_to, segs, l_track)
			if l_ratio > 0.01:
				var l_fill_out_to: float = lerpf(l_out_from, l_out_to, l_ratio)
				var l_fill_in_to: float = lerpf(l_in_from, l_in_to, l_ratio)
				var l_fill_segs: int = maxi(2, int(roundf(float(segs) * l_ratio)))
				_draw_straight_arc_band(center, inner_r, outer_r, l_out_from, l_fill_out_to, l_in_from, l_fill_in_to, l_fill_segs, Color(l_col.r, l_col.g, l_col.b, 0.94 * left_grip_alpha))
			_draw_straight_arc_outline(center, inner_r - 0.4, outer_r + 0.4, l_out_from, l_out_to, l_in_from, l_in_to, segs, l_border, 1.1)

		if right_grip_alpha > 0.02:
			var r_ratio: float = clampf(right_stam_vis / 100.0, 0.0, 1.0)
			var r_out_from: float = PI * 0.5 - off_out
			var r_out_to: float = -PI * 0.5 + off_out
			var r_in_from: float = PI * 0.5 - off_in
			var r_in_to: float = -PI * 0.5 + off_in
			var r_col: Color = _arm_fill_col(right_stam_vis, right_planted)
			var r_border := Color(0.03, 0.04, 0.055, 0.85 * right_grip_alpha)
			var r_track := Color(0.11, 0.13, 0.17, 0.58 * right_grip_alpha)
			_draw_straight_arc_band(center, inner_r, outer_r, r_out_from, r_out_to, r_in_from, r_in_to, segs, r_track)
			if r_ratio > 0.01:
				var r_fill_out_to: float = lerpf(r_out_from, r_out_to, r_ratio)
				var r_fill_in_to: float = lerpf(r_in_from, r_in_to, r_ratio)
				var r_fill_segs: int = maxi(2, int(roundf(float(segs) * r_ratio)))
				_draw_straight_arc_band(center, inner_r, outer_r, r_out_from, r_fill_out_to, r_in_from, r_fill_in_to, r_fill_segs, Color(r_col.r, r_col.g, r_col.b, 0.94 * right_grip_alpha))
			_draw_straight_arc_outline(center, inner_r - 0.4, outer_r + 0.4, r_out_from, r_out_to, r_in_from, r_in_to, segs, r_border, 1.1)

		if rope_planting or rope_loose:
			var prog: float = clampf((1.0 - rope_reel_vis) if rope_loose else rope_action_prog, 0.0, 1.0)
			var prog_r: float = 26.0
			draw_arc(center, prog_r, 0.0, TAU, 36, Color(0.03, 0.035, 0.045, 0.65), 3.0, true)
			if prog > 0.01:
				draw_arc(center, prog_r, -PI * 0.5, -PI * 0.5 + TAU * prog, 36, Color.html("#e3a84f"), 2.0, true)

	func _draw_top_left_altimeter() -> void:
		# High-contrast expedition altimeter docked top-left (readable against bright snow & dark sky)
		var x0: float = 28.0
		var y0: float = 24.0
		var track_w: float = 160.0

		var bg_rect := Rect2(x0 - 12.0, y0 - 8.0, track_w + 24.0, 68.0)
		draw_rect(Rect2(bg_rect.position + Vector2(0.0, 2.0), bg_rect.size), Color(0.01, 0.015, 0.025, 0.35))
		draw_rect(bg_rect, Color(0.055, 0.065, 0.085, 0.68))
		draw_rect(bg_rect, Color(0.85, 0.78, 0.65, 0.28), false, 1.0)

		var disp_m: int = maxi(0, int(roundf(elev_target)))
		var elev_str: String = "%dm" % disp_m
		_draw_text_shadow(font_mono, Vector2(x0, y0 + 21.0), elev_str, 24, Color.html("#ffffff"))
		_draw_text_right(font_mono, x0 + track_w, y0 + 13.0, AscentSettings.BUILD_VERSION, 9, Color(0.84, 0.80, 0.72, 0.78))
		_draw_text_shadow(font_mono, Vector2(x0 + 1.0, y0 + 36.0), "ALTITUDE", 9, Color(0.92, 0.87, 0.77, 0.92))

		if best_elev > 2.0:
			var best_m: int = int(roundf(best_elev))
			_draw_text_right(font_mono, x0 + track_w, y0 + 36.0, "PEAK %dm" % best_m, 9, Color.html("#f0bd65"))

		# High-contrast horizontal contour ruler ticks scrolling smoothly underneath
		var tape_y: float = y0 + 47.0
		draw_line(Vector2(x0, tape_y), Vector2(x0 + track_w, tape_y), Color(0.02, 0.025, 0.035, 0.70), 2.5, true)
		draw_line(Vector2(x0, tape_y), Vector2(x0 + track_w, tape_y), Color(0.92, 0.86, 0.74, 0.45), 1.0, true)

		var cx_tape: float = x0 + track_w * 0.5
		var px_per_m: float = 2.6
		var half_span_m: float = (track_w * 0.5 - 4.0) / px_per_m
		var min_t: int = maxi(0, int(floorf((elev_vis - half_span_m) / 5.0)) * 5)
		var max_t: int = int(ceilf((elev_vis + half_span_m) / 5.0)) * 5
		var cur_t: int = min_t
		while cur_t <= max_t:
			var tx: float = cx_tape + (float(cur_t) - elev_vis) * px_per_m
			if tx >= x0 + 2.0 and tx <= x0 + track_w - 2.0:
				var fade: float = clampf(1.0 - absf(tx - cx_tape) / (track_w * 0.5), 0.22, 1.0)
				var is_major: bool = (cur_t % 25 == 0)
				var th: float = 8.0 if is_major else 4.5
				draw_line(
					Vector2(tx, tape_y - th * 0.5),
					Vector2(tx, tape_y + th * 0.5),
					Color(0.98, 0.94, 0.86, (0.90 if is_major else 0.52) * fade),
					1.5 if is_major else 1.0,
					true
				)
			cur_t += 5

		# Center index pip on ruler
		draw_line(Vector2(cx_tape, tape_y - 6.5), Vector2(cx_tape, tape_y + 6.5), Color.html("#f0bd65"), 2.0, true)

		# Compact speed indicator when on foot (or climbing/falling) for direct comparison with the crawler
		if not in_car:
			var spd_box := Rect2(x0 - 12.0, y0 + 64.0, track_w + 24.0, 26.0)
			draw_rect(Rect2(spd_box.position + Vector2(0.0, 1.5), spd_box.size), Color(0.01, 0.015, 0.025, 0.30))
			draw_rect(spd_box, Color(0.055, 0.065, 0.085, 0.62))
			draw_rect(spd_box, Color(0.85, 0.78, 0.65, 0.24), false, 1.0)
			_draw_text_shadow(font_mono, Vector2(x0, y0 + 81.0), "SPEED", 9, Color(0.86, 0.82, 0.74, 0.86))
			var foot_kmh: int = maxi(0, int(roundf(player_speed_vis)))
			_draw_text_right(font_mono, x0 + track_w, y0 + 82.0, "%d KM/H  (%.1f m/s)" % [foot_kmh, player_speed_mps], 11, Color.html("#f7f2e8"))

	func _draw_bottom_center_status(cx: float, h: float) -> void:
		if in_car:
			_draw_car_dashboard(cx, h)
			return

		var bar_w: float = 192.0
		var cur_y: float = h - 34.0

		# Minimal surface indicator only on snow or glacier ice when picks are out
		if maxf(left_grip_alpha, right_grip_alpha) > 0.05 and (surface_mat == "ice" or surface_mat == "snow"):
			var s_txt: String = "GLACIER ICE · SLIPPING" if surface_mat == "ice" else "PACKED SNOW"
			var s_col: Color = Color.html("#a6ddf0") if surface_mat == "ice" else Color.html("#e3dcd0")
			var sa: float = maxf(left_grip_alpha, right_grip_alpha)
			_draw_text_center(font_mono, cx, cur_y + 10.0, s_txt, 9, Color(s_col.r, s_col.g, s_col.b, 0.84 * sa))
			cur_y -= 20.0

		# Minimalist Belay Rope tension readout + R tap yank pips when rope is active
		if rope_alpha > 0.02:
			var r_rect := Rect2(cx - bar_w * 0.5, cur_y, bar_w, 5.0)
			var t_col: Color = Color.html("#c94a42") if rope_tension_vis > 0.86 else Color.html("#d99c4a")
			_draw_text_shadow(font_mono, Vector2(r_rect.position.x, cur_y - 6.0), "BELAY %.1fm" % rope_belay, 10, Color(0.95, 0.89, 0.76, 0.90 * rope_alpha))
			_draw_text_right(font_mono, r_rect.end.x, cur_y - 6.0, "%d%%" % int(roundf(rope_tension_vis * 100.0)), 10, Color(t_col.r, t_col.g, t_col.b, rope_alpha))
			_draw_taper_bar(r_rect, rope_tension_vis, t_col, rope_alpha, false)

			# Draw tug progress pips next to belay readout while player is tapping R rapidly
			if rope_tugs > 0 and rope_tug_needed > 1:
				for pi in rope_tug_needed:
					var px_pip: float = cx - float(rope_tug_needed - 1) * 7.0 + float(pi) * 14.0
					var py_pip: float = cur_y - 10.0
					var lit: bool = pi < rope_tugs
					draw_circle(Vector2(px_pip, py_pip), 3.2, Color.html("#e3a84f") if lit else Color(0.45, 0.42, 0.36, 0.55 * rope_alpha))

			cur_y -= 26.0

		# Minimalist Vitality bar only fades in when hurt
		if hp_alpha > 0.02:
			var hp_ratio: float = clampf(hp_vis / maxf(1.0, max_hp), 0.0, 1.0)
			var hp_col: Color = Color.html("#c94a42") if hp_ratio < 0.35 else (Color.html("#d48b3b") if hp_ratio < 0.70 else Color.html("#7aa874"))
			var hp_rect := Rect2(cx - bar_w * 0.5, cur_y, bar_w, 5.0)
			_draw_text_shadow(font_mono, Vector2(hp_rect.position.x, cur_y - 6.0), "VITALITY", 10, Color(0.88, 0.84, 0.76, 0.90 * hp_alpha))
			_draw_text_right(font_mono, hp_rect.end.x, cur_y - 6.0, "%d%%" % int(roundf(hp_ratio * 100.0)), 10, Color(hp_col.r, hp_col.g, hp_col.b, hp_alpha))
			_draw_taper_bar(hp_rect, hp_ratio, hp_col, hp_alpha, false)

	func _draw_car_dashboard(cx: float, h: float) -> void:
		var dash_w: float = 264.0
		var dash_h: float = 78.0
		var x0: float = cx - dash_w * 0.5
		var y0: float = h - 116.0
		var bg := Rect2(x0, y0, dash_w, dash_h)

		draw_rect(Rect2(bg.position + Vector2(0.0, 2.0), bg.size), Color(0.01, 0.015, 0.025, 0.45))
		draw_rect(bg, Color(0.055, 0.065, 0.085, 0.76))
		var border_col: Color = Color.html("#e3a84f") if (car_spiked or car_spike_charge > 0.02 or car_igniting) else (Color.html("#a8d6eb") if car_skim else (Color.html("#8ec4d9") if car_thrusting else (Color.html("#c49356") if (car_turbo or car_surge) else Color(0.85, 0.78, 0.65, 0.32))))
		draw_rect(bg, border_col, false, 1.2)
		if car_spike_charge > 0.02 and not car_spiked:
			draw_rect(Rect2(x0 + 1.0, y0 + dash_h - 3.0, (dash_w - 2.0) * clampf(car_spike_charge, 0.0, 1.0), 2.5), Color.html("#e3a84f"))

		var spd_i: int = maxi(0, int(roundf(car_speed_vis)))
		var spd_str: String = "%d" % spd_i
		var spd_w: float = font_mono.get_string_size(spd_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_draw_text_shadow(font_mono, Vector2(x0 + 14.0, y0 + 27.0), spd_str, 24, Color.html("#ffffff"))
		_draw_text_shadow(font_mono, Vector2(x0 + 20.0 + spd_w, y0 + 27.0), "KM/H", 10, Color(0.85, 0.80, 0.72, 0.85))

		var mode_txt: String
		var mode_col: Color
		if car_igniting:
			mode_txt = "STARTING ENGINE..."
			mode_col = Color.html("#f0bd65")
		elif car_spiked:
			mode_txt = "SPIKED · ANCHORED [R]"
			mode_col = Color.html("#e3a84f")
		elif car_spike_charge > 0.02:
			mode_txt = "HOLD [R] SPIKES %d%%" % int(roundf(car_spike_charge * 100.0))
			mode_col = Color.html("#f0bd65")
		elif car_skim:
			mode_txt = "SKIM OVERDRIVE"
			mode_col = Color.html("#bce6f7")
		elif car_surge:
			mode_txt = "KINETIC SURGE"
			mode_col = Color.html("#e0be79")
		elif car_thrusting:
			mode_txt = "COLD-GAS FLOAT"
			mode_col = Color.html("#98d2e6")
		elif car_turbo:
			mode_txt = "BOOST"
			mode_col = Color.html("#d69c5c")
		elif car_airborne:
			mode_txt = "AIRBORNE"
			mode_col = Color.html("#a6ddf0")
		else:
			mode_txt = "CRAWLER · " + surface_mat.to_upper()
			mode_col = Color.html("#d4aa6a")
		_draw_text_right(font_mono, x0 + dash_w - 12.0, y0 + 21.0, mode_txt, 10, mode_col)
		var hl_txt: String = "LIGHTS ON [Z]" if car_lights else "LIGHTS OFF [Z]"
		var hl_col: Color = Color.html("#f4dfa8") if car_lights else Color(0.68, 0.65, 0.59, 0.74)
		_draw_text_right(font_mono, x0 + dash_w - 12.0, y0 + 34.0, hl_txt, 9, hl_col)

		var thr_rect := Rect2(x0 + 14.0, y0 + 55.0, dash_w - 28.0, 6.0)
		var thr_pct: int = int(roundf(clampf(car_thruster_vis, 0.0, 1.0) * 100.0))
		var thr_col: Color = Color.html("#a8d6eb") if car_thrusting else (Color.html("#c95a4c") if car_thruster_vis < 0.22 else Color.html("#bfa16b"))
		_draw_text_shadow(font_mono, Vector2(thr_rect.position.x, y0 + 50.0), "COLD-GAS FLOAT [SPACE]", 9, Color(0.95, 0.90, 0.82, 0.92))
		_draw_text_right(font_mono, thr_rect.end.x, y0 + 50.0, "%d%%" % thr_pct, 9, thr_col)
		_draw_taper_bar(thr_rect, car_thruster_vis, thr_col, 0.96, false)

		_draw_text_center(font_mono, cx, h - 10.0, "W/S Drive · A/D Steer · Shift: Boost · Space: Float · R: Spikes · Z: Lights", 9, Color(0.94, 0.90, 0.82, 0.84))



var _settings: AscentSettings
var _ui_theme: Theme

var _canvas: AscentHudCanvas
var _impact_flash: ColorRect
var _fps_lbl: Label
var _keys_hint_lbl: Label

var _bottom_alerts: VBoxContainer
var _banner_panel: PanelContainer
var _banner_sub: Label
var _banner_title: Label

var _storm_bar: PanelContainer
var _storm_label: Label
var _shelter_bar: PanelContainer
var _shelter_label: Label
var _rope_bar: PanelContainer
var _rope_label: Label
var _climb_bar: PanelContainer
var _climb_label: Label

var _help_panel: PanelContainer
var _dev_panel: PanelContainer
var _dev_label: Label
var _badge_panel: PanelContainer
var _badge_label: Label

var _start_overlay: Control
var _play_btn: Button

var _settings_panel: PanelContainer
var _terrain_page: VBoxContainer
var _fog_page: VBoxContainer
var _render_page: VBoxContainer
var _copy_btn: Button
var _reset_btn: Button
var _storm_test_btn: Button
var _chunk_debug_btn: Button
var _stage_fog_btn: Button
var _car_toggle_btn: Button
var _start_car_btn: Button
var _vehicle_model_btn: Button
var _rover_tex_btn: Button
var _vsync_btn: Button
var _ground_tex_btn: Button
var _silhouette_btn: Button
var _start_silhouette_btn: Button
var _lab_silhouette_btn: Button
var _terrain_studio: TerrainLabStudio
var _cur_stage_idx: int = 1
var _stage_warp_btns: Array[Button] = []
var _slider_bindings: Array[Dictionary] = []


var _help_visible: bool = false
var _banner_timer: float = 0.0
var _badge_timer: float = 0.0
var _impact_timer: float = 0.0
var _copy_timer: float = 0.0
var _fps_accum: float = 0.0
var _fps_val: int = 60


func setup(initial_settings: AscentSettings) -> void:
	_settings = initial_settings.clone()
	layer = 10
	_ui_theme = _build_godot_theme()
	_build_ui()
	_sync_sliders_from_settings()


func toggle_help() -> void:
	_help_visible = not _help_visible
	_help_panel.visible = _help_visible


func _process(delta: float) -> void:
	_fps_accum += delta
	if _fps_accum >= 0.25:
		_fps_accum = 0.0
		_fps_val = int(round(Engine.get_frames_per_second()))
		if is_instance_valid(_fps_lbl):
			_fps_lbl.text = "%d FPS" % _fps_val
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			_banner_panel.visible = false
	if _badge_timer > 0.0:
		_badge_timer -= delta
		if _badge_timer <= 0.0:
			_badge_panel.visible = false
	if _impact_timer > 0.0:
		_impact_timer -= delta
		_impact_flash.color.a = maxf(0.0, (_impact_timer / 0.18) * 0.32)
	if _copy_timer > 0.0:
		_copy_timer -= delta
		if _copy_timer <= 0.0:
			_copy_btn.text = "Copy JSON"


func on_hud_updated(snap: Dictionary) -> void:
	var active: bool = bool(snap["is_active"])
	var open: bool = bool(snap["settings_open"])
	var show_hud: bool = active and not open

	_canvas.hud_visible = show_hud
	_canvas.visible = show_hud
	_canvas.queue_redraw()
	_fps_lbl.visible = show_hud
	_keys_hint_lbl.visible = show_hud
	_bottom_alerts.visible = show_hud
	_help_panel.visible = show_hud and _help_visible
	_start_overlay.visible = not active and not open
	_settings_panel.visible = open

	var elev: float = float(snap["elevation"])
	_play_btn.text = "Resume Climb (Space / Esc)" if elev > 5.0 else "Start Climb (Space)"

	_canvas.elev_target = elev
	_canvas.best_elev = float(snap.get("best_elevation", elev))

	_canvas.hp_target = clampf(float(snap.get("health", 100.0)), 0.0, 100.0)
	_canvas.max_hp = maxf(1.0, float(snap.get("max_health", 100.0)))
	_canvas.dev_fly = bool(snap.get("dev_fly", false))

	_canvas.left_stam_target = clampf(float(snap.get("left_stamina", 100.0)), 0.0, 100.0)
	_canvas.right_stam_target = clampf(float(snap.get("right_stamina", 100.0)), 0.0, 100.0)
	_canvas.show_left_grip = bool(snap.get("show_left_stamina", false))
	_canvas.show_right_grip = bool(snap.get("show_right_stamina", false))
	_canvas.left_planted = bool(snap.get("left_planted", false))
	_canvas.right_planted = bool(snap.get("right_planted", false))
	_canvas.surface_mat = str(snap.get("surface_mat", "rock"))

	_canvas.in_range = bool(snap["in_range"])
	_canvas.aim_anchor = bool(snap.get("aim_anchor", false))

	var in_car_val: bool = bool(snap.get("in_car", false))
	var car_near_val: bool = bool(snap.get("car_near", false))
	_canvas.in_car = in_car_val
	_canvas.player_speed_kmh = int(snap.get("player_speed_kmh", 0))
	_canvas.player_speed_mps = float(snap.get("player_speed_mps", 0.0))
	_canvas.car_speed_kmh = int(snap.get("car_speed_kmh", 0))
	_canvas.car_thruster = clampf(float(snap.get("car_thruster", 1.0)), 0.0, 1.0)
	_canvas.car_thrusting = bool(snap.get("car_thrusting", false))
	_canvas.car_turbo = bool(snap.get("car_turbo", false))
	_canvas.car_skim = bool(snap.get("car_skim", false))
	_canvas.car_surge = bool(snap.get("car_surge", false))
	_canvas.car_spiked = bool(snap.get("car_spiked", false))
	_canvas.car_spike_charge = clampf(float(snap.get("car_spike_charge", 0.0)), 0.0, 1.0)
	_canvas.car_igniting = bool(snap.get("car_igniting", false))
	_canvas.car_lights = bool(snap.get("car_lights", false))
	_canvas.car_airborne = bool(snap.get("car_airborne", false))

	if is_instance_valid(_keys_hint_lbl):
		if in_car_val:
			_keys_hint_lbl.text = "E: Stand Up · Scroll: Cockpit · U: Texture · P: Poly · F3: Terrain Lab · F4: Tex Lab · R: Spikes · Shift: Boost · Z: Lights"

		elif car_near_val:
			_keys_hint_lbl.text = "E: Doors / Cabinet / Drive at Wheel · X: Spawn Crawler (Creative Mode) · U: Texture · P: Poly · F3: Terrain Lab · F4: Tex Lab · Tab: Settings"
		else:
			_keys_hint_lbl.text = "X: Spawn Crawler (Creative Mode) · U: Texture · P: Poly · F3: Terrain Lab · F4: Tex Lab · T: Wind · H: Keys · Tab: Settings"

	if is_instance_valid(_car_toggle_btn):
		_car_toggle_btn.text = "Stand Up (E)" if in_car_val else ("Summon Crawler (X · Creative)" if car_near_val else "Spawn Crawler (X · Creative)")
	if is_instance_valid(_start_car_btn):
		_start_car_btn.text = "Stand Up (E)" if in_car_val else ("Summon Crawler (X · Creative)" if car_near_val else "Spawn Crawler (X · Creative)")
	if snap.has("vehicle_model"):
		_settings.vehicle_model = clampi(int(snap["vehicle_model"]), 0, 2)
		if is_instance_valid(_vehicle_model_btn):
			_vehicle_model_btn.text = "Crawler Model: %s" % VehicleMeshBuilder.get_model_label(_settings.vehicle_model)
	if snap.has("terrain_texture_enabled"):
		_settings.terrain_texture_enabled = bool(snap["terrain_texture_enabled"])
		if is_instance_valid(_ground_tex_btn):
			_ground_tex_btn.text = "Ground Texture: ON (U)" if _settings.terrain_texture_enabled else "Ground Texture: OFF (U)"
	if snap.has("rover_texture_enabled"):
		_settings.rover_texture_enabled = bool(snap["rover_texture_enabled"])
		if is_instance_valid(_rover_tex_btn):
			_rover_tex_btn.text = "Rover Texture: ON (PBR) (U)" if _settings.rover_texture_enabled else "Rover Texture: OFF (Flat) (U)"

	_canvas.rope_active = bool(snap.get("rope_active", false))
	_canvas.rope_loose = bool(snap.get("rope_loose", false))
	_canvas.rope_reel_scroll = clampf(float(snap.get("rope_reel_scroll", 0.0)), 0.0, 1.0)
	_canvas.rope_belay = float(snap.get("rope_belay", 0.0))
	_canvas.rope_tension_target = clampf(float(snap.get("rope_tension", 0.0)), 0.0, 1.0)
	_canvas.rope_planting = bool(snap.get("rope_planting", false))
	_canvas.rope_tugs = int(snap.get("rope_tugs", 0))
	_canvas.rope_tug_needed = int(snap.get("rope_tug_needed", 2))
	_canvas.rope_tug_anim = float(snap.get("rope_tug_anim", 0.0))
	_canvas.rope_action_prog = clampf(float(snap.get("rope_action_prog", 0.0)), 0.0, 1.0)

	# Temporary debugging / status prompts
	var storm_phase: String = str(snap["storm_phase"])
	var storm_timer: float = float(snap["storm_timer"])
	if storm_phase == "warning":
		_storm_bar.visible = true
		_storm_label.text = "GALE WARNING (%.1fs) — Duck into Cave (C) or Anchor (R)" % storm_timer
	elif storm_phase == "storm":
		_storm_bar.visible = true
		_storm_label.text = "BLIZZARD GALE (%.1fs) — SEEK SHELTER OR ROPE" % storm_timer
	else:
		_storm_bar.visible = false

	var shelter_text: String = str(snap["shelter_text"])
	_shelter_bar.visible = not shelter_text.is_empty()
	_shelter_label.text = shelter_text

	var rope_text: String = str(snap["rope_text"])
	_rope_bar.visible = not rope_text.is_empty()
	_rope_label.text = rope_text

	var climb_text: String = str(snap["climb_prompt_text"])
	_climb_bar.visible = not climb_text.is_empty()
	_climb_label.text = climb_text

	var stage_idx: int = int(snap.get("stage_index", 0))
	_cur_stage_idx = stage_idx
	_update_stage_button_highlights(stage_idx)
	var s1_fog: int = int(snap.get("stage1_fog_mode", _settings.stage1_fog_mode))

	var s2_fog: int = int(snap.get("stage2_fog_mode", _settings.stage2_fog_mode))
	_settings.stage1_fog_mode = s1_fog
	_settings.stage2_fog_mode = s2_fog
	if is_instance_valid(_reset_btn):
		_reset_btn.disabled = not _settings.is_modified()

	var chunk_on: bool = bool(snap.get("chunk_debug", false))
	var s1_labels: Array[String] = ["30% Fog", "20% Fog", "40% Fog", "OFF"]
	var s2_labels: Array[String] = ["30% Fog", "25% Fog", "40% Fog", "OFF"]

	if is_instance_valid(_storm_test_btn):
		var storm_active_ui: bool = bool(snap.get("dev_force_storm", false)) or storm_phase != "calm"
		_storm_test_btn.text = "Test Wind: ON (T)" if storm_active_ui else "Test Wind: OFF (T)"

	if is_instance_valid(_chunk_debug_btn):
		_chunk_debug_btn.text = "Chunks: ON" if chunk_on else "Chunks: OFF"

	var dev_active: bool = bool(snap["dev_active"])
	_dev_panel.visible = dev_active
	if dev_active:
		var fly_str: String = "ON" if _canvas.dev_fly else "OFF"
		var cx: int = int(snap.get("chunk_x", 0))
		var cb: int = int(snap.get("chunk_band", 0))
		var grid_str: String = "ON" if chunk_on else "OFF"
		_dev_label.text = "DEV GOD  |  %d FPS  |  Chunk (%d, %d)  |  Grid: %s  |  Fly: %s (F)  |  Speed: %dx (V)  |  Warp: 1–4  |  Hide: G" % [_fps_val, cx, cb, grid_str, fly_str, int(snap["dev_speed"])]


func on_stage_changed(_idx: int, sub: String, title: String) -> void:
	_banner_sub.text = sub.to_upper()
	_banner_title.text = title
	_banner_panel.visible = true
	_banner_timer = 3.8


func on_badge_triggered(text: String) -> void:
	_badge_label.text = text
	_badge_panel.visible = true
	_badge_timer = 2.6


func on_impact_flashed() -> void:
	_impact_timer = 0.18
	_impact_flash.color.a = 0.32


func _build_godot_theme() -> Theme:
	var th := Theme.new()
	var ui_font := SystemFont.new()
	ui_font.font_names = PackedStringArray(["Segoe UI", "Arial", "Liberation Sans", "DejaVu Sans"])
	ui_font.font_weight = 600
	th.default_font = ui_font
	th.default_font_size = 13

	var panel_sb := _make_flat_box(Color.html("#16181cee"), Color.html("#8c734e"), 4, 12, 8)
	th.set_stylebox("panel", "PanelContainer", panel_sb)

	var btn_norm := _make_flat_box(Color.html("#23252a"), Color.html("#786346"), 3, 14, 7)
	var btn_hover := _make_flat_box(Color.html("#30333a"), Color.html("#c49a58"), 3, 14, 7)
	var btn_press := _make_flat_box(Color.html("#17191d"), Color.html("#e3a84f"), 3, 14, 7)
	var btn_dis := _make_flat_box(Color.html("#18191d"), Color.html("#38342e"), 3, 14, 7)
	th.set_stylebox("normal", "Button", btn_norm)
	th.set_stylebox("hover", "Button", btn_hover)
	th.set_stylebox("pressed", "Button", btn_press)
	th.set_stylebox("focus", "Button", btn_hover)
	th.set_stylebox("disabled", "Button", btn_dis)
	th.set_color("font_color", "Button", Color.html("#efe8da"))
	th.set_color("font_hover_color", "Button", Color.html("#ffffff"))
	th.set_color("font_pressed_color", "Button", Color.html("#f4d69c"))
	th.set_color("font_disabled_color", "Button", Color.html("#756f64"))

	var tab_panel := _make_flat_box(Color.html("#15171b"), Color.html("#5c4e3a"), 0, 0, 0)
	var tab_sel := _make_flat_box(Color.html("#23262c"), Color.html("#c49a58"), 0, 14, 7)
	tab_sel.border_width_top = 2
	tab_sel.border_width_bottom = 0
	var tab_unsel := _make_flat_box(Color.html("#131518"), Color.html("#38332b"), 0, 14, 7)
	var tab_hov := _make_flat_box(Color.html("#1d2025"), Color.html("#786346"), 0, 14, 7)
	th.set_stylebox("panel", "TabContainer", tab_panel)
	th.set_stylebox("tab_selected", "TabContainer", tab_sel)
	th.set_stylebox("tab_unselected", "TabContainer", tab_unsel)
	th.set_stylebox("tab_hovered", "TabContainer", tab_hov)
	th.set_color("font_selected_color", "TabContainer", Color.html("#faf4e8"))
	th.set_color("font_unselected_color", "TabContainer", Color.html("#9c9383"))

	var slider_bg := StyleBoxFlat.new()
	slider_bg.bg_color = Color.html("#0e1013")
	slider_bg.border_color = Color.html("#524737")
	slider_bg.set_border_width_all(1)
	slider_bg.set_corner_radius_all(2)
	slider_bg.content_margin_top = 4
	slider_bg.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", slider_bg)

	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = Color.html("#c9944c")
	slider_fill.set_corner_radius_all(2)
	th.set_stylebox("grabber_area", "HSlider", slider_fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)

	var sep_sb := StyleBoxLine.new()
	sep_sb.color = Color.html("#423c32")
	sep_sb.thickness = 1
	th.set_stylebox("separator", "HSeparator", sep_sb)

	th.set_color("font_color", "Label", Color.html("#efe8da"))
	th.set_color("font_shadow_color", "Label", Color(0.015, 0.02, 0.03, 0.80))
	th.set_constant("shadow_offset_x", "Label", 1)
	th.set_constant("shadow_offset_y", "Label", 1)
	return th


func _make_flat_box(
	bg: Color,
	border: Color,
	radius: int = 3,
	pad_x: int = 12,
	pad_y: int = 8
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _build_ui() -> void:
	var root := Control.new()
	root.theme = _ui_theme
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_canvas = AscentHudCanvas.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_canvas)

	_impact_flash = ColorRect.new()
	_impact_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_impact_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_impact_flash.color = Color(0.65, 0.14, 0.12, 0.0)
	root.add_child(_impact_flash)

	# Always-visible top-right FPS readout + quiet keys hint
	_fps_lbl = Label.new()
	_fps_lbl.text = "%d FPS" % _fps_val
	_fps_lbl.anchor_left = 1.0
	_fps_lbl.anchor_right = 1.0
	_fps_lbl.anchor_top = 0.0
	_fps_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fps_lbl.offset_right = -20
	_fps_lbl.offset_top = 12
	_fps_lbl.add_theme_font_size_override("font_size", 12)
	_fps_lbl.add_theme_color_override("font_color", Color.html("#f0e9db"))
	_fps_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.045, 0.055, 0.90))
	_fps_lbl.add_theme_constant_override("outline_size", 3)
	root.add_child(_fps_lbl)

	_keys_hint_lbl = Label.new()
	_keys_hint_lbl.text = "X: Spawn Crawler (Creative Mode) · U: Texture · P: Poly · F3: Terrain Lab · F4: Tex Lab · T: Wind · H: Keys · Tab: Settings"
	_keys_hint_lbl.anchor_left = 1.0
	_keys_hint_lbl.anchor_right = 1.0
	_keys_hint_lbl.anchor_top = 0.0
	_keys_hint_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_keys_hint_lbl.offset_right = -20
	_keys_hint_lbl.offset_top = 30
	_keys_hint_lbl.add_theme_font_size_override("font_size", 11)
	_keys_hint_lbl.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85, 0.80))
	_keys_hint_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.055, 0.065, 0.85))
	_keys_hint_lbl.add_theme_constant_override("outline_size", 3)
	root.add_child(_keys_hint_lbl)

	_build_shared_alerts_and_panels(root)
	_build_start_overlay(root)
	_build_settings_panel(root)

	_terrain_studio = TerrainLabStudio.new()
	_terrain_studio.name = "TerrainLabStudio"
	root.add_child(_terrain_studio)
	_terrain_studio.setup(_ui_theme, _settings)
	_terrain_studio.apply_requested.connect(func(next_s: AscentSettings) -> void:
		_settings = next_s.clone()
		_settings.save_to_disk()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	_terrain_studio.studio_closed.connect(func(next_s: AscentSettings, _mod: bool) -> void:
		_settings = next_s.clone()
		_sync_sliders_from_settings()
		terrain_lab_open_requested.emit(false)
	)


func open_terrain_studio() -> void:
	if is_instance_valid(_terrain_studio):
		terrain_lab_open_requested.emit(true)
		_terrain_studio.open_studio(_settings, _cur_stage_idx)


func close_terrain_studio() -> void:
	if is_instance_valid(_terrain_studio) and _terrain_studio.visible:
		_terrain_studio.close_studio(true)


func is_terrain_studio_open() -> bool:
	return is_instance_valid(_terrain_studio) and _terrain_studio.visible


func _build_shared_alerts_and_panels(root: Control) -> void:
	_help_panel = PanelContainer.new()
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.anchor_left = 1.0
	_help_panel.anchor_right = 1.0
	_help_panel.anchor_top = 0.0
	_help_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_help_panel.offset_right = -20
	_help_panel.offset_top = 54
	_help_panel.visible = false
	_help_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#15171bf2"), Color.html("#8c734e"), 4, 14, 10))
	root.add_child(_help_panel)

	var help_vb := VBoxContainer.new()
	help_vb.add_theme_constant_override("separation", 6)
	_help_panel.add_child(help_vb)
	var help_hdr := Label.new()
	help_hdr.text = "CLIMBING CONTROLS"
	help_hdr.add_theme_font_size_override("font_size", 11)
	help_hdr.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	help_vb.add_child(help_hdr)
	help_vb.add_child(_make_controls_grid())

	_bottom_alerts = VBoxContainer.new()
	_bottom_alerts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_alerts.anchor_left = 0.5
	_bottom_alerts.anchor_right = 0.5
	_bottom_alerts.anchor_top = 1.0
	_bottom_alerts.anchor_bottom = 1.0
	_bottom_alerts.offset_left = -360
	_bottom_alerts.offset_right = 360
	_bottom_alerts.offset_top = -255
	_bottom_alerts.offset_bottom = -78
	_bottom_alerts.alignment = BoxContainer.ALIGNMENT_END
	_bottom_alerts.add_theme_constant_override("separation", 6)
	root.add_child(_bottom_alerts)

	_banner_panel = PanelContainer.new()
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_panel.visible = false
	_banner_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#15171be8"), Color.html("#8c734e"), 4, 26, 10))
	_bottom_alerts.add_child(_banner_panel)

	var banner_vb := VBoxContainer.new()
	banner_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_vb.add_theme_constant_override("separation", 2)
	_banner_panel.add_child(banner_vb)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 11)
	_banner_sub.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	banner_vb.add_child(_banner_sub)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 20)
	_banner_title.add_theme_color_override("font_color", Color.html("#faf6ed"))
	banner_vb.add_child(_banner_title)

	_storm_bar = _make_status_bar(Color.html("#2a1617eb"), Color.html("#c94a42"), Color.html("#f9d6d2"))
	_storm_label = _storm_bar.get_child(0) as Label
	_bottom_alerts.add_child(_storm_bar)

	_shelter_bar = _make_status_bar(Color.html("#16231beb"), Color.html("#7aa874"), Color.html("#d7ecd3"))
	_shelter_label = _shelter_bar.get_child(0) as Label
	_bottom_alerts.add_child(_shelter_bar)

	_rope_bar = _make_status_bar(Color.html("#261e13eb"), Color.html("#d49b46"), Color.html("#faeccd"))
	_rope_label = _rope_bar.get_child(0) as Label
	_bottom_alerts.add_child(_rope_bar)

	_climb_bar = _make_status_bar(Color.html("#191b20eb"), Color.html("#9c8f78"), Color.html("#efeae0"))
	_climb_label = _climb_bar.get_child(0) as Label
	_bottom_alerts.add_child(_climb_bar)

	_dev_panel = PanelContainer.new()
	_dev_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dev_panel.anchor_left = 0.0
	_dev_panel.anchor_right = 1.0
	_dev_panel.anchor_top = 1.0
	_dev_panel.anchor_bottom = 1.0
	_dev_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dev_panel.visible = false
	var dev_sb := _make_flat_box(Color.html("#121317eb"), Color.html("#4a4236"), 0, 16, 4)
	dev_sb.border_width_left = 0
	dev_sb.border_width_right = 0
	dev_sb.border_width_bottom = 0
	_dev_panel.add_theme_stylebox_override("panel", dev_sb)
	root.add_child(_dev_panel)

	_dev_label = Label.new()
	_dev_label.add_theme_font_size_override("font_size", 11)
	_dev_label.add_theme_color_override("font_color", Color.html("#e3a84f"))
	_dev_panel.add_child(_dev_label)

	_badge_panel = PanelContainer.new()
	_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_panel.anchor_left = 1.0
	_badge_panel.anchor_right = 1.0
	_badge_panel.anchor_top = 1.0
	_badge_panel.anchor_bottom = 1.0
	_badge_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_badge_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_badge_panel.offset_right = -24
	_badge_panel.offset_bottom = -72
	_badge_panel.visible = false
	_badge_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#16181ceb"), Color.html("#c49a58"), 3, 12, 6))
	root.add_child(_badge_panel)

	_badge_label = Label.new()
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_badge_label.add_theme_font_size_override("font_size", 12)
	_badge_label.add_theme_color_override("font_color", Color.html("#f5eedf"))
	_badge_panel.add_child(_badge_label)


func _make_controls_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4)

	var pairs: Array[Array] = [
		["WASD / Arrows", "Move & Steer (On Foot or Snow Crawler)"],
		["X", "Spawn Crawler (Creative Mode)"],
		["E", "Doors / Cabinet / Drive at Wheel"],
		["U", "Toggle All Textures (Terrain, Rocks & Rover)"],
		["P", "Toggle Low-Poly Facets (Crisp Faceted / Smooth)"],
		["Scroll Wheel (In Car)", "Zoom Chase Cam In / Out Into First-Person Cockpit"],
		["F1 / F2 / F3 / F4", "Terrain Inspector / Chunks / Terrain Lab / Texture Lab"],
		["6 / 7 / 8 / 9", "Warp to Stage 1 / 2 / 3 / 4 (Anytime, On Foot or Driving)"],
		["Space", "Jump (Foot) · Cold-Gas Float (In Crawler)"],


		["Shift", "Sprint (Foot) · Boost / Hover-Skim with Space (In Crawler)"],
		["C", "Crouch (On Foot)"],
		["Q or 1", "Draw / Sheathe Ice Picks"],
		["LMB / RMB", "Left / Right Pick (Look to Steer Climb)"],
		["R", "Drive/Yank Piton (Foot) · Hold R / Tap R Release Ice-Spades (In Crawler)"],
		["Z", "Toggle Wide Crawler Headlights (In Crawler)"],
		["Mouse Wheel", "Scroll Down: Tighten Belay / Reel In · Scroll Up: Slack / Push Out"],
		["T", "Toggle Test Wind Storm (Any Altitude)"],
		["G", "Toggle Dev God Mode (No Damage, Inf Stamina, Fly: F, Speed: V, Warp: 1–4)"],
		["Tab / O", "Settings"],
		["Esc", "Pause / Resume Climb"],
	]
	for p in pairs:
		var k := Label.new()
		k.text = str(p[0])
		k.add_theme_font_size_override("font_size", 12)
		k.add_theme_color_override("font_color", Color.html("#d4aa6a"))
		grid.add_child(k)

		var d := Label.new()
		d.text = str(p[1])
		d.add_theme_font_size_override("font_size", 12)
		d.add_theme_color_override("font_color", Color.html("#ede7db"))
		grid.add_child(d)

	return grid


func _make_status_bar(bg: Color, accent: Color, text_col: Color) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pc.visible = false
	var sb := _make_flat_box(bg, accent, 3, 14, 5)
	sb.border_width_left = 3
	pc.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", text_col)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.72))
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	pc.add_child(lbl)
	return pc


func _build_start_overlay(root: Control) -> void:
	_start_overlay = ColorRect.new()
	_start_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_start_overlay.color = Color(0.04, 0.045, 0.055, 0.56)
	root.add_child(_start_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 0)
	card.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#15171bf2"), Color.html("#8c734e"), 5, 26, 22))
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	card.add_child(vb)

	var title := Label.new()
	title.text = "PEAK OF ETERNITY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color.html("#faf6ed"))
	vb.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Alpine Ascent · Build %s" % AscentSettings.BUILD_VERSION
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	vb.add_child(subtitle)

	vb.add_child(HSeparator.new())

	var controls_box := PanelContainer.new()
	controls_box.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#101215"), Color.html("#4a4033"), 3, 14, 10))
	vb.add_child(controls_box)
	controls_box.add_child(_make_controls_grid())

	var btn_row := HBoxContainer.new()

	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	vb.add_child(btn_row)

	_play_btn = Button.new()
	_play_btn.text = "Start Climb (Space)"
	_play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#805828"), Color.html("#d4aa6a"), 3, 18, 9))
	_play_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#9c6d33"), Color.html("#edc788"), 3, 18, 9))
	_play_btn.pressed.connect(func() -> void: start_requested.emit())
	btn_row.add_child(_play_btn)

	_start_car_btn = Button.new()
	_start_car_btn.text = "Spawn Crawler (X · Creative)"
	_start_car_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#2b3640"), Color.html("#ea6f28"), 3, 14, 9))
	_start_car_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#374552"), Color.html("#ff964d"), 3, 14, 9))
	_start_car_btn.pressed.connect(func() -> void: car_toggle_requested.emit())
	btn_row.add_child(_start_car_btn)

	var tune_btn := Button.new()
	tune_btn.text = "Settings (Tab)"
	tune_btn.pressed.connect(func() -> void: settings_open_requested.emit(true))
	btn_row.add_child(tune_btn)

	_start_silhouette_btn = Button.new()
	_start_silhouette_btn.text = "Silhouettes: ON"
	_start_silhouette_btn.tooltip_text = "Toggle distant mountain silhouettes on or off"
	_start_silhouette_btn.pressed.connect(func() -> void:
		_settings.show_distant_silhouette = not _settings.show_distant_silhouette
		_settings.save_to_disk()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	btn_row.add_child(_start_silhouette_btn)

	if not Engine.is_embedded_in_editor():
		var quit_btn := Button.new()
		quit_btn.text = "Quit"
		quit_btn.pressed.connect(func() -> void: get_tree().quit())
		btn_row.add_child(quit_btn)


func _build_settings_panel(root: Control) -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.anchor_left = 1.0
	_settings_panel.anchor_right = 1.0
	_settings_panel.anchor_top = 0.0
	_settings_panel.anchor_bottom = 1.0
	_settings_panel.offset_left = -410
	_settings_panel.offset_right = -14
	_settings_panel.offset_top = 14
	_settings_panel.offset_bottom = -14
	_settings_panel.visible = false
	_settings_panel.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#15171bf5"), Color.html("#7c6747"), 4, 0, 0))
	root.add_child(_settings_panel)

	var main_vb := VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 0)
	_settings_panel.add_child(main_vb)

	var hdr := MarginContainer.new()
	hdr.add_theme_constant_override("margin_left", 14)
	hdr.add_theme_constant_override("margin_right", 10)
	hdr.add_theme_constant_override("margin_top", 10)
	hdr.add_theme_constant_override("margin_bottom", 8)
	main_vb.add_child(hdr)

	var hdr_hb := HBoxContainer.new()
	hdr.add_child(hdr_hb)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "Settings"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_size_override("font_size", 15)
	hdr_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	hdr_hb.add_child(hdr_lbl)

	var close_btn := Button.new()
	close_btn.text = "Close (Tab / Esc)"
	close_btn.add_theme_font_size_override("font_size", 12)
	close_btn.pressed.connect(func() -> void: settings_open_requested.emit(false))
	hdr_hb.add_child(close_btn)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vb.add_child(tabs)

	_render_page = _make_tab_scroll(tabs, "General")
	_terrain_page = _make_tab_scroll(tabs, "Terrain Lab")

	var test_row := HBoxContainer.new()

	test_row.add_theme_constant_override("separation", 6)
	_render_page.add_child(test_row)

	_storm_test_btn = Button.new()
	_storm_test_btn.text = "Test Wind: OFF (T)"
	_storm_test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_storm_test_btn.add_theme_font_size_override("font_size", 11)
	_storm_test_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#1f242c"), Color.html("#6886a6"), 3, 10, 6))
	_storm_test_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#29313d"), Color.html("#93b8de"), 3, 10, 6))
	_storm_test_btn.pressed.connect(func() -> void: storm_toggle_requested.emit())
	test_row.add_child(_storm_test_btn)

	_chunk_debug_btn = Button.new()
	_chunk_debug_btn.text = "Voxel LOD: OFF"
	_chunk_debug_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chunk_debug_btn.add_theme_font_size_override("font_size", 11)
	_chunk_debug_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#1c2426"), Color.html("#5f8e94"), 3, 10, 6))
	_chunk_debug_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#243134"), Color.html("#84c4cc"), 3, 10, 6))
	_chunk_debug_btn.pressed.connect(func() -> void: chunk_debug_toggle_requested.emit())
	test_row.add_child(_chunk_debug_btn)

	_add_slider(_render_page, "Master Volume", "master_volume", 0.0, 1.0, 0.05, "%", "Master audio volume (0% = muted, 100% = full volume).")
	_add_slider(_render_page, "Fog Density", "fog_density", 0.0, 2.0, 0.05, "x", "Overall fog density (0.0x = crystal clear, 2.0x = heavy mountain fog).")
	_add_slider(_render_page, "Camera FOV", "base_fov", 60.0, 95.0, 1.0, "°", "Field of view angle.")
	_add_slider(_render_page, "Render Distance", "render_distance", 300.0, 1800.0, 50.0, " m", "Draw distance & streamed 3D voxel mountain range.")

	var fs_btn := Button.new()
	fs_btn.text = "Toggle Fullscreen (F11)"
	fs_btn.pressed.connect(func() -> void:
		var cur_mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or cur_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	)
	_render_page.add_child(fs_btn)

	_vsync_btn = Button.new()
	_vsync_btn.text = "VSync: ON (Monitor Cap)"
	_vsync_btn.pressed.connect(func() -> void:
		_settings.vsync_enabled = not _settings.vsync_enabled
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	_render_page.add_child(_vsync_btn)

	_ground_tex_btn = Button.new()
	_ground_tex_btn.text = "Ground Texture: ON"
	_ground_tex_btn.pressed.connect(func() -> void:
		_settings.terrain_texture_enabled = not _settings.terrain_texture_enabled
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	_render_page.add_child(_ground_tex_btn)

	_silhouette_btn = Button.new()
	_silhouette_btn.text = "Mountain Silhouette: ON"
	_silhouette_btn.pressed.connect(func() -> void:
		_settings.show_distant_silhouette = not _settings.show_distant_silhouette
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	_render_page.add_child(_silhouette_btn)

	_vehicle_model_btn = Button.new()
	_vehicle_model_btn.text = "Crawler Model: %s" % VehicleMeshBuilder.get_model_label(_settings.vehicle_model)
	_vehicle_model_btn.pressed.connect(func() -> void:
		vehicle_model_cycle_requested.emit()
	)
	_render_page.add_child(_vehicle_model_btn)

	_rover_tex_btn = Button.new()
	_rover_tex_btn.text = "Rover Texture: ON (PBR) (U)" if _settings.rover_texture_enabled else "Rover Texture: OFF (Flat) (U)"
	_rover_tex_btn.pressed.connect(func() -> void:
		rover_texture_toggle_requested.emit()
	)
	_render_page.add_child(_rover_tex_btn)

	# --- Terrain Lab Tab (Native C++ 3D Smooth Voxel Mountain) ---
	var open_studio_btn := Button.new()
	open_studio_btn.text = "Open 3D Terrain Lab Studio (Isolated Orbit View)"
	open_studio_btn.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#805828"), Color.html("#d4aa6a"), 3, 14, 9))
	open_studio_btn.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#9c6d33"), Color.html("#edc788"), 3, 14, 9))
	open_studio_btn.pressed.connect(open_terrain_studio)
	_terrain_page.add_child(open_studio_btn)

	_lab_silhouette_btn = Button.new()
	_lab_silhouette_btn.text = "Mountain Silhouettes: ON"
	_lab_silhouette_btn.tooltip_text = "Toggle distant mountain silhouettes on or off"
	_lab_silhouette_btn.pressed.connect(func() -> void:
		_settings.show_distant_silhouette = not _settings.show_distant_silhouette
		_settings.save_to_disk()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	_terrain_page.add_child(_lab_silhouette_btn)

	var lab_note := Label.new()
	lab_note.text = "Quick Terrain Tweaks (or open the 3D Studio above for isolated Stage I–IV slices, noise/hill/path/canyon tuning, and Walkability Slope Map)."
	lab_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab_note.add_theme_font_size_override("font_size", 11)
	lab_note.add_theme_color_override("font_color", Color.html("#b8a98f"))
	_terrain_page.add_child(lab_note)

	_add_slider(_terrain_page, "Overall Steepness", "overall_steepness", 0.50, 1.75, 0.05, "x", "Global mountain slope angle across all 4 stages.")
	_add_slider(_terrain_page, "Poly Faceting (Astroneer)", "poly_faceting", 0.00, 1.00, 0.05, "", "0.00 = ultra smooth · 0.85+ = crisp Astroneer low-poly facets.")
	_add_slider(_terrain_page, "Steep Cliff Patch Coverage", "cliff_coverage", 0.00, 2.00, 0.05, "x", "Amount of steep cliff bastion patches vs calmer ground.")
	_add_slider(_terrain_page, "Walkable Path Width", "pass_width", 0.30, 2.40, 0.05, "x", "Width of winding walkable/drivable corridors between cliff patches.")
	_add_slider(_terrain_page, "Canyon Depth (0 = OFF)", "canyon_strength", 0.00, 2.00, 0.05, "x", "Optional winding 3D canyons cut into Stage II–III cliffs.")

	var reset_terrain_btn := Button.new()
	reset_terrain_btn.text = "Reset Terrain Defaults"
	reset_terrain_btn.pressed.connect(func() -> void:
		_settings.reset_terrain_defaults()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	_terrain_page.add_child(reset_terrain_btn)

	var footer := PanelContainer.new()
	footer.add_theme_stylebox_override("panel", _make_flat_box(Color.html("#111316"), Color.html("#4a4033"), 0, 14, 10))
	main_vb.add_child(footer)

	_reset_btn = Button.new()
	_reset_btn.text = "Reset All"
	_reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_btn.pressed.connect(func() -> void:
		_settings.reset_defaults()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	footer.add_child(_reset_btn)


func _make_stage_warp_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var labels: Array[String] = ["Stage 1 (6)", "Stage 2 (7)", "Stage 3 (8)", "Stage 4 (9)"]
	for si in 4:
		var stage_num: int = si + 1
		var b := Button.new()
		b.text = labels[si]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 11)
		b.set_meta("stage_num", stage_num)
		b.pressed.connect(stage_warp_requested.emit.bind(stage_num))
		row.add_child(b)
		_stage_warp_btns.append(b)
	_update_stage_button_highlights(_cur_stage_idx)
	return row


func _update_stage_button_highlights(stage_idx: int) -> void:
	for b in _stage_warp_btns:
		if not is_instance_valid(b):
			continue
		var s_num: int = int(b.get_meta("stage_num", 1))
		var is_cur: bool = (s_num - 1 == stage_idx)
		if is_cur:
			b.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#5e431f"), Color.html("#e3a84f"), 3, 8, 6))
			b.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#735327"), Color.html("#f4c978"), 3, 8, 6))
		else:
			b.add_theme_stylebox_override("normal", _make_flat_box(Color.html("#21242b"), Color.html("#695b45"), 3, 8, 6))
			b.add_theme_stylebox_override("hover", _make_flat_box(Color.html("#2e323c"), Color.html("#c49a58"), 3, 8, 6))


func _add_preset_btn(row: HBoxContainer, label_text: String, cb: Callable) -> void:

	var b := Button.new()
	b.text = label_text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(func() -> void:
		cb.call()
		_sync_sliders_from_settings()
		_emit_settings_update()
	)
	row.add_child(b)


func _make_tab_scroll(tabs: TabContainer, tab_title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	scroll.add_child(margin)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 12)
	margin.add_child(vb)
	return vb


func _add_slider(
	parent: VBoxContainer,
	label_text: String,
	prop_name: String,
	min_v: float,
	max_v: float,
	step_v: float,
	suffix: String,
	hint_text: String
) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)

	var top := HBoxContainer.new()
	row.add_child(top)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 12)
	top.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.add_theme_color_override("font_color", Color.html("#d4aa6a"))
	top.add_child(val_lbl)

	var slider := HSlider.new()
	slider.scrollable = false
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value_changed.connect(func(v: float) -> void:
		_settings.set(prop_name, v)
		val_lbl.text = _fmt_val(v, step_v, suffix)
		_emit_settings_update()
	)
	row.add_child(slider)

	if not hint_text.is_empty():
		var hint := Label.new()
		hint.text = hint_text
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color.html("#9c9587"))
		row.add_child(hint)

	_slider_bindings.append({
		"prop": prop_name,
		"slider": slider,
		"val_lbl": val_lbl,
		"step": step_v,
		"suffix": suffix,
	})


func _fmt_val(v: float, step_v: float, suffix: String) -> String:
	if suffix == "%":
		var pct: int = int(roundf(v * 100.0))
		return "0% (Muted)" if pct <= 0 else "%d%%" % pct
	if is_equal_approx(step_v, roundf(step_v)):
		return "%.0f%s" % [v, suffix]
	return "%.2f%s" % [v, suffix]


func _sync_sliders_from_settings() -> void:
	for b in _slider_bindings:
		var prop: String = str(b["prop"])
		var slider: HSlider = b["slider"]
		var val_lbl: Label = b["val_lbl"]
		var v: float = float(_settings.get(prop))
		slider.set_value_no_signal(v)
		val_lbl.text = _fmt_val(v, float(b["step"]), str(b["suffix"]))
	if is_instance_valid(_vsync_btn):
		_vsync_btn.text = "VSync: ON (Monitor Cap)" if _settings.vsync_enabled else "VSync: OFF (Uncapped)"
	if is_instance_valid(_ground_tex_btn):
		_ground_tex_btn.text = "Ground Texture: ON (U)" if _settings.terrain_texture_enabled else "Ground Texture: OFF (U)"
	if is_instance_valid(_silhouette_btn):
		_silhouette_btn.text = "Mountain Silhouette: ON" if _settings.show_distant_silhouette else "Mountain Silhouette: OFF"
	if is_instance_valid(_start_silhouette_btn):
		_start_silhouette_btn.text = "Silhouettes: ON" if _settings.show_distant_silhouette else "Silhouettes: OFF"
	if is_instance_valid(_lab_silhouette_btn):
		_lab_silhouette_btn.text = "Mountain Silhouettes: ON" if _settings.show_distant_silhouette else "Mountain Silhouettes: OFF"
	if is_instance_valid(_vehicle_model_btn):
		_vehicle_model_btn.text = "Crawler Model: %s" % VehicleMeshBuilder.get_model_label(_settings.vehicle_model)
	if is_instance_valid(_rover_tex_btn):
		_rover_tex_btn.text = "Rover Texture: ON (PBR) (U)" if _settings.rover_texture_enabled else "Rover Texture: OFF (Flat) (U)"
	_reset_btn.disabled = not _settings.is_modified()


func _emit_settings_update() -> void:
	_reset_btn.disabled = not _settings.is_modified()
	settings_changed.emit(_settings.clone())
