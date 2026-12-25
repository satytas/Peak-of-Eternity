shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float u_wind_strength = 0.22;
uniform float u_roughness = 0.85;
uniform float u_alpine_tussock = 0.0;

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
uniform float u_storm_strength = 0.0;

global uniform vec3 g_world_origin;
global uniform vec3 g_rover_pos;
global uniform vec3 g_rover_right;
global uniform vec3 g_rover_fwd;

varying vec3 v_raw_world_pos;
varying float v_spot_gold;
varying float v_spot_lime;
varying float v_spot_russet;
varying float v_spot_sage;
varying float v_blade_var;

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
	vec3 inst_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float cam_d = length(inst_origin - u_cam_pos);
	float dist_shrink = 1.0 - smoothstep(155.0, 255.0, cam_d);
	vec3 drv = inst_origin - g_rover_pos;
	float rx = abs(dot(drv, g_rover_right));
	float rz = abs(dot(drv, g_rover_fwd));
	float ry = drv.y;
	float in_rv = (1.0 - smoothstep(1.75, 2.15, rx)) * (1.0 - smoothstep(3.45, 3.95, rz)) * step(-1.2, ry) * step(ry, 2.8);
	dist_shrink *= (1.0 - in_rv);
	float mid_full = 1.0 + smoothstep(48.0, 155.0, cam_d) * 0.34 * dist_shrink;

	float h_w = clamp(UV.y, 0.0, 1.0);
	float gust = u_wind_strength + u_storm_strength * 0.65;
	vec3 wave_p = inst_origin + g_world_origin;
	float wave = sin(TIME * (2.05 + u_storm_strength * 2.3) + wave_p.x * 0.22 + wave_p.z * 0.18);
	float ripple = cos(TIME * 3.2 + wave_p.x * 0.68 - wave_p.z * 0.52);

	VERTEX.x *= dist_shrink * mid_full;
	VERTEX.z *= dist_shrink * mid_full;
	VERTEX.y *= dist_shrink * (1.0 + smoothstep(80.0, 230.0, cam_d) * 0.22 * dist_shrink);
	VERTEX.x += (wave * 0.16 + ripple * 0.05) * h_w * h_w * gust * dist_shrink;
	VERTEX.z += (wave * 0.09 - ripple * 0.04) * h_w * h_w * gust * dist_shrink;
	VERTEX.y -= abs(wave) * 0.035 * h_w * gust * dist_shrink;

	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Broad sweeping Cold Northern Alpine meadow zones (blends invisibly with textured alpine turf ground!)
	v_spot_gold = smoothstep(0.42, 0.80, fog_noise2d(wave_p.xz * 0.014 + vec2(4.2, -7.1)));
	v_spot_lime = smoothstep(0.32, 0.74, fog_noise2d(wave_p.xz * 0.018 + vec2(-9.5, 3.8)));
	v_spot_russet = smoothstep(0.56, 0.86, fog_noise2d(wave_p.xz * 0.022 + vec2(11.3, 12.6)));
	v_spot_sage = smoothstep(0.30, 0.74, fog_noise2d(wave_p.xz * 0.015 + vec2(-2.1, -13.4)));
	v_blade_var = UV.x;
}

void fragment() {
	// Crisp Cold Mountain Foothills palette with richer tonal variety: deep spruce hollows, frosted blue-sage, mountain heather & pale sedge
	vec3 deep_spruce = vec3(0.044, 0.118, 0.064);
	vec3 alpine_sage = vec3(0.082, 0.158, 0.118);
	vec3 mountain_moss = vec3(0.096, 0.172, 0.070);
	vec3 frosted_sedge = vec3(0.185, 0.212, 0.132);
	vec3 alpine_heather = vec3(0.168, 0.118, 0.096);

	vec3 patch_col = mix(deep_spruce, alpine_sage, v_spot_sage * 0.78);
	patch_col = mix(patch_col, mountain_moss, v_spot_lime * 0.70);
	patch_col = mix(patch_col, frosted_sedge, v_spot_gold * 0.74);
	patch_col = mix(patch_col, alpine_heather, v_spot_russet * 0.62);
	vec3 blade_col = mix(patch_col * 0.84, mix(patch_col, frosted_sedge, 0.30) * 1.16, v_blade_var);
	vec3 col = COLOR.rgb * blade_col;

	// Subtle chilly alpine white/pale-blue meadow flowers on ~4% of tips (Stage I only)
	float tip_mask = smoothstep(0.84, 0.99, UV.y);
	float flower_chance = step(0.958, v_blade_var) * tip_mask * (0.4 + 0.6 * v_spot_sage) * (1.0 - u_alpine_tussock);
	col = mix(col, vec3(0.76, 0.84, 0.92), flower_chance * 0.72);

	// Stage II sheltered boulder-base golden-olive alpine cushion tussock palette (muted & grounded — ZERO neon green!)
	if (u_alpine_tussock > 0.5) {
		vec3 tuss_root = vec3(0.115, 0.112, 0.082);
		vec3 tuss_olive = vec3(0.148, 0.164, 0.106);
		vec3 tuss_straw = vec3(0.245, 0.222, 0.148);
		vec3 tuss_mid = mix(tuss_olive, tuss_straw, clamp(v_spot_gold * 0.65 + v_blade_var * 0.35, 0.0, 1.0));
		col = mix(tuss_root, tuss_mid, smoothstep(0.05, 0.88, UV.y)) * (0.85 + 0.30 * v_blade_var);
	}

	ALBEDO = col;
	ROUGHNESS = u_roughness;
	METALLIC = 0.0;
	SPECULAR = 0.04;
	BACKLIGHT = col * 0.30;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.82));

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
	horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.35, 0.85, u_night_mix));
	FOG = vec4(mix(base_fog_col, horizon_haze_col, horizon_fog), final_fog);
}
