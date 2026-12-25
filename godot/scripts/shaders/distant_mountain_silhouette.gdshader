shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

uniform sampler2D u_depth_tex : hint_depth_texture, filter_nearest;

global uniform vec3 g_world_origin;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;
uniform float u_curve_amount = 0.0;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0024;
uniform float u_render_distance = 850.0;
uniform float u_horizon_fade_start = 0.56;

uniform float u_approach_fog = 0.0;
uniform float u_fog_wall_near = 850.0;
uniform float u_fog_wall_far = 850.0;
uniform vec3 u_sky_top_color : source_color = vec3(0.345, 0.576, 0.820);
uniform float u_sky_curve = 0.16;
uniform float u_mist_band_y = 256.0;
uniform float u_mist_band_depth = 155.0;
uniform float u_mist_band_strength = 0.0;
uniform vec3 u_mist_lit_color : source_color = vec3(0.86, 0.91, 0.96);
uniform vec3 u_mist_shadow_color : source_color = vec3(0.50, 0.62, 0.75);

uniform float u_stage2_y = 256.0;
uniform float u_snow_line_y = 960.0;
uniform float u_cloud_top_y = 1760.0;
uniform float u_night_mix = 0.0;
uniform float u_storm_strength = 0.0;
uniform vec3 u_lod_center = vec3(0.0);

varying vec3 v_raw_world_pos;
varying vec3 v_world_norm;

float sil_hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 41.7);
	return fract(p.x * p.y);
}

float sil_noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(sil_hash21(i), sil_hash21(i + vec2(1.0, 0.0)), u.x),
		mix(sil_hash21(i + vec2(0.0, 1.0)), sil_hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 cam_to_frag = v_raw_world_pos - u_cam_pos;
	float cam_dist = length(cam_to_frag);
	if (cam_dist <= 110.0) {
		discard;
	}

	// Camera near = 0.05 -> depth at 800-5000m is 0.00001..0.00006 in reverse-Z; sky clear is 0.0
	float depth_raw = texture(u_depth_tex, SCREEN_UV).r;
	if (depth_raw > 0.000001) {
		discard;
	}

	vec3 true_wp = v_raw_world_pos + g_world_origin;
	vec3 true_cam_pos = u_cam_pos + g_world_origin;

	// Distant silhouette only belongs above the player's current elevation and below Stage IV
	float dist_view_mask = 1.0 - smoothstep(u_snow_line_y + 90.0, u_cloud_top_y - 240.0, true_cam_pos.y);
	float above_cam_mask = smoothstep(u_cam_pos.y - 45.0, u_cam_pos.y + 75.0, v_raw_world_pos.y);
	if (dist_view_mask <= 0.005 || above_cam_mask <= 0.005) {
		discard;
	}

	vec3 view_dir = normalize(cam_to_frag);
	float sky_t = 0.0;
	if (view_dir.y > 0.0) {
		float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
		sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, u_sky_curve)), 0.0, 1.0);
	}
	vec3 sky_match_col = mix(u_fog_color, u_sky_top_color, sky_t);

	// Exact horizon handoff color matching mountain_curve_fog.gdshader
	vec3 horizon_haze_col = mix(u_fog_color, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
	horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.35, 0.85, u_night_mix));

	// Smooth geometric alpine relief driven by true 3D ridges + subtle granite strata (no sponge/bubble noise texture)
	vec3 n_w = normalize(v_world_norm);
	vec3 sun_dir = normalize(vec3(0.68, 0.48, 0.55));
	float ndotl = clamp(dot(n_w, sun_dir) * 0.56 + 0.44, 0.0, 1.0);
	float strata = sil_noise2d(vec2(true_wp.x * 0.0036, true_wp.y * 0.0095 + true_wp.x * 0.0012));
	float face_lit = smoothstep(0.18, 0.84, ndotl * 0.86 + (strata - 0.5) * 0.22);

	// Blur high-altitude micro-contrast progressively toward the summit so the peak gets softer/blurrier as it goes up
	float top_blur = smoothstep(u_cloud_top_y + 260.0, u_cloud_top_y + 2320.0, true_wp.y);
	face_lit = mix(face_lit, 0.52, top_blur * 0.58);

	// Lower slopes reflect real stone & granite (and muted pine-earth near Stage I); snow starts only above snow line
	float slope_flat = clamp(n_w.y, 0.0, 1.0);
	float forest_stone_t = smoothstep(u_stage2_y - 45.0, u_stage2_y + 95.0, true_wp.y);
	vec3 lower_earth_shadow = vec3(0.09, 0.13, 0.11);
	vec3 lower_earth_lit = vec3(0.16, 0.21, 0.18);
	vec3 granite_shadow = vec3(0.13, 0.14, 0.17);
	vec3 granite_lit = vec3(0.28, 0.29, 0.32);

	vec3 stone_shadow = mix(lower_earth_shadow, granite_shadow, forest_stone_t);
	vec3 stone_lit = mix(lower_earth_lit, granite_lit, forest_stone_t);
	vec3 rock_day = mix(stone_shadow, stone_lit, face_lit);

	// Snow builds naturally above snow line on ridges/slopes while steeper granite ribs stay visible dark stone
	float snow_band = smoothstep(u_snow_line_y + 10.0, u_snow_line_y + 520.0, true_wp.y + (strata - 0.5) * 180.0);
	float cliff_cut = smoothstep(0.26, 0.68, slope_flat * 0.72 + strata * 0.34);
	float snow_mask = clamp(snow_band * cliff_cut * (0.42 + 0.58 * face_lit), 0.0, 1.0);
	snow_mask = mix(snow_mask, snow_band * 0.78, top_blur * 0.45);

	vec3 snow_shadow = mix(horizon_haze_col * 0.72, vec3(0.42, 0.47, 0.54), 0.52);
	vec3 snow_lit = mix(horizon_haze_col, vec3(0.84, 0.86, 0.90), 0.62);
	vec3 snow_day = mix(snow_shadow, snow_lit, face_lit);

	vec3 day_sil = mix(rock_day, snow_day, snow_mask);
	vec3 night_sil = mix(vec3(0.05, 0.08, 0.16), vec3(0.12, 0.18, 0.30), face_lit * (0.65 + 0.35 * snow_mask));
	vec3 sil_tint = mix(day_sil, night_sil, u_night_mix);

	// 1. Start 100% matched to the stage's exact horizon_haze_col past live chunk borders and ease reveal in very smoothly
	float seam_t = smoothstep(u_render_distance * 1.00, u_render_distance * 2.75, cam_dist);
	float seam_reveal = seam_t * seam_t * (3.0 - 2.0 * seam_t);

	// 2. Deeper atmospheric fogginess + progressive upper-peak aerial dissolve + lateral wing fade
	float far_haze = smoothstep(u_render_distance * 2.4, u_render_distance * 8.6, cam_dist) * 0.38;
	float upper_dissolve = top_blur * 0.66;
	float lat_wing_fade = smoothstep(1900.0, 2750.0, abs(true_wp.x - u_lod_center.x));

	float storm_damp = 1.0 - clamp(u_storm_strength * 0.80, 0.0, 0.80);
	float fog_veil = mix(0.62, 0.46, clamp(u_approach_fog, 0.0, 1.0));
	float sil_strength = seam_reveal * (1.0 - max(max(upper_dissolve, far_haze), lat_wing_fade)) * fog_veil * storm_damp;

	// Blend the atmospheric fog backdrop seamlessly from the stage's exact horizon_haze_col near the border into sky_match_col above
	float upper_sky_t = smoothstep(u_cloud_top_y - 260.0, u_cloud_top_y + 1500.0, true_wp.y);
	vec3 base_sky_fog = mix(horizon_haze_col, sky_match_col, clamp(max(upper_sky_t, lat_wing_fade), 0.0, 1.0));
	vec3 final_col = mix(base_sky_fog, sil_tint, sil_strength);

	// Blur/feather the upper mountain silhouette outline into the sky (zero sharp summit polygon cutout)
	float upper_rim_w = smoothstep(u_cloud_top_y + 60.0, u_cloud_top_y + 1700.0, true_wp.y);
	float rim_dot = abs(dot(n_w, view_dir));
	float rim_soften = mix(1.0, smoothstep(0.02, 0.32, rim_dot), upper_rim_w * 0.85);
	float summit_fade = 1.0 - smoothstep(u_cloud_top_y + 1550.0, u_cloud_top_y + 2450.0, true_wp.y) * 0.55;
	float lat_edge_alpha = 1.0 - smoothstep(2350.0, 2820.0, abs(true_wp.x - u_lod_center.x));

	ALBEDO = final_col;
	ALPHA = clamp(dist_view_mask * above_cam_mask * lat_edge_alpha * rim_soften * summit_fade, 0.0, 1.0);
}
