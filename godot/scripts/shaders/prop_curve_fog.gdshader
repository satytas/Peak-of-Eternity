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

void vertex() {
	v_local_y = VERTEX.y;
	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wl = length(wn);
	v_world_norm = wl > 1e-5 ? (wn / wl) : vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec3 base_col = u_albedo * COLOR.rgb;
	float rough_val = u_roughness;
	if (u_terrain_rock_match > 0.5) {
		float true_wy = v_raw_world_pos.y + g_world_origin.y;
		float s1_m = 1.0 - smoothstep(g_stage2_y - 24.0, g_stage2_y + 24.0, true_wy);
		float s3_m = smoothstep(g_stage3_y - 110.0, g_stage3_y + 130.0, true_wy);
		float s4_m = smoothstep(g_stage4_y - 75.0, g_stage4_y + 90.0, true_wy);

		vec3 s1_rock = mix(vec3(0.118, 0.116, 0.108), vec3(0.168, 0.162, 0.150), smoothstep(0.35, 0.80, v_world_norm.y));
		vec3 s2_rock = mix(vec3(0.095, 0.100, 0.114), vec3(0.210, 0.200, 0.186), smoothstep(0.38, 0.82, v_world_norm.y));
		vec3 s3_rock = mix(vec3(0.084, 0.098, 0.128), vec3(0.188, 0.205, 0.232), smoothstep(0.38, 0.82, v_world_norm.y));
		vec3 s4_rock = mix(vec3(0.058, 0.070, 0.098), vec3(0.138, 0.155, 0.192), smoothstep(0.38, 0.82, v_world_norm.y));
		vec3 match_col = mix(mix(mix(s2_rock, s3_rock, s3_m), s4_rock, s4_m), s1_rock, s1_m);

		// Preserve subtle faceted rock shading from mesh vertex colors
		float vc_lum = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
		match_col *= mix(0.84, 1.16, clamp(vc_lum, 0.0, 1.0));

		// Stage I moss cap on upward-facing forest rock tops
		float s1_moss = s1_m * smoothstep(0.42, 0.78, v_world_norm.y);
		match_col = mix(match_col, vec3(0.112, 0.162, 0.084), s1_moss * 0.72);

		// Stage III-IV snow dusting on upward-facing ledges
		float s3_snow = smoothstep(g_stage3_y + 40.0, g_stage3_y + 260.0, true_wy);
		float up_snow = smoothstep(0.54, 0.82, v_world_norm.y) * s3_snow;
		match_col = mix(match_col, vec3(0.80, 0.85, 0.93), up_snow * 0.82);
		rough_val = mix(rough_val, 0.76, up_snow * 0.6);

		// Grounded contact AO at base so rocks feel solidly seated in terrain
		match_col *= mix(0.72, 1.0, smoothstep(-0.08, 0.42, v_local_y));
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
		final_fog = max(final_fog, pf);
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
