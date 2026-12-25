shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 u_albedo : source_color = vec3(1.0);
uniform float u_roughness = 0.9;
uniform float u_metallic = 0.0;
uniform float u_snow_cap_y = 99999.0;
uniform float u_ice_rim = 0.0;
uniform float u_terrain_rock_match = 0.0;
uniform float u_prop_fade_start = 99999.0;
uniform float u_prop_fade_end = 99999.0;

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
uniform float u_fog_enabled = 1.0;
uniform vec3 u_sky_top_color : source_color = vec3(0.345, 0.576, 0.820);
uniform float u_sky_curve = 0.16;
uniform float u_mist_band_y = 256.0;
uniform float u_mist_band_depth = 155.0;
uniform float u_mist_band_strength = 0.0;
uniform vec3 u_mist_lit_color : source_color = vec3(0.86, 0.91, 0.96);
uniform vec3 u_mist_shadow_color : source_color = vec3(0.50, 0.62, 0.75);
uniform float u_cloud_top = 1760.0;
uniform float u_above_cloud_fog = 0.0;
uniform float u_night_mix = 0.0;

global uniform vec3 g_world_origin;
global uniform float g_stage2_y;
global uniform float g_stage3_y;
global uniform float g_stage4_y;

varying vec3 v_raw_world_pos;
varying vec3 v_world_norm;
varying float v_local_y;

float fog_hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 41.7);
	return fract(p.x * p.y);
}

float fog_noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(fog_hash21(i), fog_hash21(i + vec2(1.0, 0.0)), u.x),
		mix(fog_hash21(i + vec2(0.0, 1.0)), fog_hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float bayer4(vec2 p) {
	int ix = int(mod(floor(p.x), 4.0));
	int iy = int(mod(floor(p.y), 4.0));
	int idx = iy * 4 + ix;
	if (idx == 0) return 0.03125;
	if (idx == 1) return 0.53125;
	if (idx == 2) return 0.15625;
	if (idx == 3) return 0.65625;
	if (idx == 4) return 0.78125;
	if (idx == 5) return 0.28125;
	if (idx == 6) return 0.90625;
	if (idx == 7) return 0.40625;
	if (idx == 8) return 0.21875;
	if (idx == 9) return 0.71875;
	if (idx == 10) return 0.09375;
	if (idx == 11) return 0.59375;
	if (idx == 12) return 0.96875;
	if (idx == 13) return 0.46875;
	if (idx == 14) return 0.84375;
	return 0.34375;
}

void vertex() {
	v_local_y = VERTEX.y;
	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wl = length(wn);
	v_world_norm = wl > 1e-5 ? (wn / wl) : vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec3 cam_to_frag_early = v_raw_world_pos - u_cam_pos;
	float cam_dist_early = length(cam_to_frag_early);
	if (u_prop_fade_end < 50000.0 && cam_dist_early > u_prop_fade_start) {
		float fade_t = smoothstep(u_prop_fade_start, u_prop_fade_end, cam_dist_early);
		if (fade_t > 0.001 && bayer4(FRAGCOORD.xy) < fade_t) {
			discard;
		}
	}

	vec3 base_col = u_albedo * COLOR.rgb;
	float rough_val = u_roughness;
	if (u_terrain_rock_match > 0.5) {
		vec3 true_p = v_raw_world_pos + g_world_origin;
		float true_wy = true_p.y;
		float s1_m = 1.0 - smoothstep(g_stage2_y - 24.0, g_stage2_y + 24.0, true_wy);
		float s3_m = smoothstep(g_stage3_y - 110.0, g_stage3_y + 130.0, true_wy);
		float s4_m = smoothstep(g_stage4_y - 75.0, g_stage4_y + 90.0, true_wy);

		// Decode baked Firewatch/Over-the-Hill masks from vertex color (R=bevel catch, G=AO, B=slab tone)
		float bevel_hi = COLOR.r;
		float rock_ao = clamp(COLOR.g, 0.25, 1.0);
		float slab_var = COLOR.b;

		// Stylized painterly world-space rock strata & broad planar value variation (zero UV seams!)
		float strata = fog_noise2d(vec2(true_p.x * 0.075 + true_p.z * 0.075, true_p.y * 0.38));
		float painter_n = fog_noise2d(true_p.xz * 0.048 + vec2(true_p.y * 0.03, -true_p.y * 0.02));
		float up_lit = smoothstep(0.32, 0.82, v_world_norm.y);

		// Harmonious mid-value palettes per stage (matched 1:1 to terrain lighting — zero chalky grey or black pimples!)
		vec3 s1_rock = mix(vec3(0.095, 0.094, 0.086), vec3(0.158, 0.152, 0.138), up_lit);
		vec3 s2_rock = mix(vec3(0.102, 0.105, 0.116), vec3(0.208, 0.198, 0.184), up_lit);
		vec3 s3_rock = mix(vec3(0.140, 0.168, 0.218), vec3(0.228, 0.256, 0.305), up_lit);
		vec3 s4_rock = mix(vec3(0.108, 0.135, 0.196), vec3(0.188, 0.218, 0.286), up_lit);
		vec3 match_col = mix(mix(mix(s2_rock, s3_rock, s3_m), s4_rock, s4_m), s1_rock, s1_m);

		// Apply crisp bevel rim highlight, painterly strata, slab separation & crevice/base AO
		match_col *= mix(0.90, 1.24, smoothstep(0.56, 0.98, bevel_hi));
		match_col *= mix(0.88, 1.12, slab_var);
		match_col *= mix(0.90, 1.09, strata * 0.65 + painter_n * 0.35);
		match_col *= mix(0.62, 1.0, rock_ao);
		match_col *= mix(0.76, 1.0, smoothstep(-0.15, 0.55, v_local_y));

		// Stage I lush stylized alpine moss draping over tops AND upper shoulder bevels (clearly visible from ground eye-level!)
		float moss_patch = fog_noise2d(true_p.xz * 0.38 + vec2(true_p.y * 0.28, -true_p.y * 0.22));
		float s1_top_moss = smoothstep(0.36, 0.58, v_world_norm.y + (moss_patch - 0.5) * 0.22);
		float s1_drape = smoothstep(0.22, 0.52, v_world_norm.y) * smoothstep(0.45, 1.35, v_local_y) * smoothstep(0.36, 0.70, moss_patch);
		float s1_moss = s1_m * clamp(max(s1_top_moss, s1_drape * 0.85), 0.0, 1.0);
		vec3 moss_col = mix(vec3(0.068, 0.128, 0.052), vec3(0.118, 0.188, 0.074), moss_patch);
		match_col = mix(match_col, moss_col, s1_moss * 0.92);
		rough_val = mix(rough_val, 0.94, s1_moss * 0.7);

		// Stage III-IV crisp sculpted Over-the-Hill snow cap blanketing flat upper shelves!
		float s3_snow = smoothstep(g_stage3_y + 15.0, g_stage3_y + 210.0, true_wy);
		float up_snow = smoothstep(0.50, 0.64, v_world_norm.y + (painter_n - 0.5) * 0.10) * s3_snow;
		vec3 snow_cap_col = mix(vec3(0.84, 0.89, 0.96), vec3(0.78, 0.85, 0.95), s4_m);
		match_col = mix(match_col, snow_cap_col, up_snow * 0.94);
		rough_val = mix(rough_val, 0.72, up_snow * 0.75);

		base_col = match_col;
	} else if (u_snow_cap_y < 50000.0) {
		float true_wy = v_raw_world_pos.y + g_world_origin.y;
		float s3_snow = smoothstep(u_snow_cap_y - 30.0, u_snow_cap_y + 70.0, true_wy);
		float s4_dark = smoothstep(u_snow_cap_y + 760.0, u_snow_cap_y + 920.0, true_wy);
		// Shift Stage IV rocks slightly darker toward moonlit basalt
		base_col = mix(base_col, base_col * vec3(0.62, 0.68, 0.82), s4_dark * 0.72);
		// Crisp alpine snow dusting on upward-facing granite ledges in Stage III-IV
		float up_snow = smoothstep(0.50, 0.78, v_world_norm.y) * s3_snow * (1.0 - s4_dark * 0.45);
		base_col = mix(base_col, vec3(0.84, 0.89, 0.96), up_snow * 0.88);
		rough_val = mix(rough_val, 0.74, up_snow * 0.6);
	}
	ALBEDO = base_col;
	ROUGHNESS = rough_val;
	METALLIC = u_metallic;
	if (u_ice_rim > 0.01) {
		float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.5);
		EMISSION = vec3(0.28, 0.72, 0.96) * fres * u_ice_rim * (0.45 + 0.55 * u_night_mix);
	}

	vec3 cam_to_frag = v_raw_world_pos - u_cam_pos;
	float cam_dist = length(cam_to_frag);
	vec2 frag_to_cam_xz = cam_to_frag.xz;
	float horiz_len = length(frag_to_cam_xz);
	float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, u_cam_right)) / horiz_len : 0.0;
	float angle_weight = smoothstep(u_side_fog_start_angle, 0.94, abs_sin_angle);
	float dist_fade = smoothstep(24.0, 96.0, cam_dist) * smoothstep(18.0, 72.0, horiz_len);
	float side_boost = angle_weight * angle_weight * dist_fade * u_side_fog_strength;

	float eff_depth = cam_dist * (1.0 + side_boost * 1.05);
	float base_fog = 1.0 - exp(-u_fog_density * u_fog_density * eff_depth * eff_depth);

	vec3 true_wp = v_raw_world_pos + g_world_origin;
	float wisp_a = fog_noise2d(true_wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
	float wisp_b = fog_noise2d(vec2(true_wp.x * 0.018 - TIME * 0.036, true_wp.y * 0.022 + true_wp.z * 0.011));
	float mist_tex = wisp_a * 0.62 + wisp_b * 0.38;

	float approach_w = clamp(u_approach_fog, 0.0, 1.0);
	float fog_start_frac = mix(u_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
	float default_start = u_render_distance * fog_start_frac;
	float default_end = u_render_distance * 0.94;
	float wall_blend = clamp(approach_w * 1.15, 0.0, 0.85);
	float fog_start_dist = mix(default_start, min(default_start, u_fog_wall_near), wall_blend) + (mist_tex - 0.5) * 44.0 * approach_w;
	float fog_end_dist = mix(default_end, min(default_end, u_fog_wall_far), wall_blend);
	fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
	float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
	float horizon_fog = pow(ramp_raw, 1.35) * clamp(u_fog_enabled, 0.0, 1.0);

	float below_cloud_veil = u_above_cloud_fog * (1.0 - smoothstep(u_cloud_top - 65.0, u_cloud_top - 4.0, true_wp.y));

	float final_fog = clamp(max(max(base_fog, horizon_fog), below_cloud_veil), 0.0, 1.0);
	if (u_prop_fade_end < 50000.0) {
		float pf = smoothstep(u_prop_fade_start, u_prop_fade_end, cam_dist);
		final_fog = max(final_fog, pf * 0.65);
	}

	vec3 view_dir = normalize(cam_to_frag);
	float sky_t = 0.0;
	if (view_dir.y > 0.0) {
		float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
		sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, u_sky_curve)), 0.0, 1.0);
	}
	vec3 sky_match_col = mix(u_fog_color, u_sky_top_color, sky_t);

	vec3 mist_col = mix(u_mist_shadow_color, u_mist_lit_color, clamp(mist_tex * 1.10 - 0.05, 0.0, 1.0));
	vec3 base_fog_col = mix(u_fog_color, mist_col, clamp(approach_w * 0.24, 0.0, 0.24));
	base_fog_col = mix(base_fog_col, vec3(0.09, 0.14, 0.26), below_cloud_veil * 0.78);

	vec3 horizon_haze_col = mix(u_fog_color, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
	horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.30, 0.85, u_night_mix));

	vec3 final_fog_col = mix(base_fog_col, horizon_haze_col, horizon_fog);
	FOG = vec4(final_fog_col, final_fog);
}
