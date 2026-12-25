shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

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
uniform float u_cloud_top = 1760.0;
uniform float u_above_cloud_fog = 0.0;
uniform float u_night_mix = 0.0;

varying vec3 v_raw_world_pos;

float w_hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 41.7);
	return fract(p.x * p.y);
}

float w_noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(w_hash21(i), w_hash21(i + vec2(1.0, 0.0)), u.x),
		mix(w_hash21(i + vec2(0.0, 1.0)), w_hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	float bob = sin(UV.x * 0.45 + TIME * 1.45) * cos(UV.y * 0.35 - TIME * 1.65) * 0.014 * smoothstep(0.15, 0.55, COLOR.r);
	VERTEX.y += bob;
	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 true_wp = v_raw_world_pos + g_world_origin;
	vec3 cam_to_frag = v_raw_world_pos - u_cam_pos;
	float cam_dist = length(cam_to_frag);
	vec3 view_dir = normalize(cam_to_frag);

	// Isotropic river-surface coordinates: UV.x = meters across, UV.y = slope arc-length (downstream flow toward -UV.y)
	// Constant TIME rates prevent spatial gradient phase shearing into concentric contour rings!
	float pond_calm = COLOR.g;
	float shore_mask = COLOR.r;
	vec2 surf_uv = UV;

	// Four non-orthogonal smooth wave trains with uniform constant speeds (pond_calm modulates amplitude only)
	vec2 d1 = vec2(0.32, 0.947);
	vec2 d2 = vec2(-0.48, 0.877);
	vec2 d3 = vec2(0.79, 0.613);
	vec2 d4 = vec2(-0.84, 0.543);
	float ph1 = dot(surf_uv, d1) * 1.55 + TIME * 1.45;
	float ph2 = dot(surf_uv, d2) * 2.25 + TIME * 1.80;
	float ph3 = dot(surf_uv, d3) * 3.40 + TIME * 1.15;
	float ph4 = dot(surf_uv, d4) * 4.80 + TIME * 1.55;

	float wave_h = sin(ph1) * 0.36 + sin(ph2) * 0.28 + sin(ph3) * 0.20 + sin(ph4) * 0.16;
	vec2 grad = cos(ph1) * d1 * 0.36 + cos(ph2) * d2 * 0.28 + cos(ph3) * d3 * 0.20 + cos(ph4) * d4 * 0.16;

	// Reverse-Z depth thickness check for exact terrain-intersected shoreline feathering
	float water_thick = 0.58;
	float depth_raw = texture(u_depth_tex, SCREEN_UV).r;
	if (depth_raw > 0.000001) {
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
		vec4 view_p = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
		if (abs(view_p.w) > 0.00001) {
			float bg_depth = -view_p.z / view_p.w;
			float w_depth = -VERTEX.z;
			water_thick = max(0.0, bg_depth - w_depth);
		}
	}

	float bank_warp = (w_noise2d(true_wp.xz * 0.36) - 0.5) * 0.10;
	float edge_fade = smoothstep(0.0, clamp(0.24 + bank_warp, 0.12, 0.36), water_thick) * smoothstep(0.01, 0.16, shore_mask + bank_warp * 0.40);
	// Delicate thin ripple highlight only right at active stream edge (zero thick fuzzy white halo!)
	float shore_foam = (1.0 - smoothstep(0.01, 0.09, water_thick)) * smoothstep(0.08, 0.26, shore_mask) * (1.0 - pond_calm * 0.78);
	float foam = clamp(shore_foam * 0.24, 0.0, 0.30);

	// Smooth wave normal tangent frame in view space
	vec3 w_tang_x = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	vec3 w_tang_y = normalize(cross(w_tang_x, NORMAL));
	float ripple_amp = mix(0.11, 0.038, pond_calm) * smoothstep(0.04, 0.32, shore_mask);
	vec3 n_base = FRONT_FACING ? NORMAL : -NORMAL;
	NORMAL = normalize(n_base + (w_tang_x * grad.x + w_tang_y * grad.y) * ripple_amp);

	// Crystal-clear Firewatch alpine water: transparent teal shallows, deep slate-cerulean pools, crisp sky Fresnel
	float ndv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float fres = 0.04 + 0.64 * pow(1.0 - ndv, 3.8);
	vec3 shallow_col = vec3(0.055, 0.215, 0.225);
	vec3 deep_col = vec3(0.018, 0.095, 0.175);
	vec3 sky_refl = mix(u_fog_color, u_sky_top_color, 0.58) * 0.90;
	vec3 water_col = mix(shallow_col, deep_col, clamp(water_thick * 0.72 + pond_calm * 0.24, 0.0, 1.0));
	water_col = mix(water_col, sky_refl, fres * 0.66);
	water_col = mix(water_col, vec3(0.90, 0.95, 0.98), foam);

	ALBEDO = water_col;
	ROUGHNESS = mix(0.04, 0.20, foam);
	METALLIC = 0.02;
	SPECULAR = 0.86;
	float base_alpha = mix(0.22, 0.86, clamp(water_thick * 0.62 + pond_calm * 0.22 + fres * 0.62 + foam * 0.50, 0.0, 1.0));
	ALPHA = clamp(edge_fade * base_alpha, 0.0, 0.90);

	vec2 frag_to_cam_xz = cam_to_frag.xz;
	float horiz_len = length(frag_to_cam_xz);
	float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, u_cam_right)) / horiz_len : 0.0;
	float angle_weight = smoothstep(u_side_fog_start_angle, 0.94, abs_sin_angle);
	float dist_fade = smoothstep(24.0, 96.0, cam_dist) * smoothstep(18.0, 72.0, horiz_len);
	float side_boost = angle_weight * angle_weight * dist_fade * u_side_fog_strength;

	float eff_depth = cam_dist * (1.0 + side_boost * 1.05);
	float base_fog = 1.0 - exp(-u_fog_density * u_fog_density * eff_depth * eff_depth);

	float wisp_a = w_noise2d(true_wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
	float wisp_b = w_noise2d(vec2(true_wp.x * 0.018 - TIME * 0.036, true_wp.y * 0.022 + true_wp.z * 0.011));
	float mist_tex = wisp_a * 0.62 + wisp_b * 0.38;

	float approach_w = clamp(u_approach_fog, 0.0, 1.0);
	float fog_start_frac = mix(u_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
	float fog_start_dist = u_render_distance * fog_start_frac + (mist_tex - 0.5) * 44.0 * approach_w;
	float fog_end_dist = u_render_distance * 0.94;
	fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
	float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
	float horizon_fog = pow(ramp_raw, 1.35) * smoothstep(0.0, 0.00025, u_fog_density);

	float below_cloud_veil = u_above_cloud_fog * smoothstep(u_cloud_top - 4.0, u_cloud_top - 65.0, true_wp.y);
	float final_fog = clamp(max(max(base_fog, horizon_fog), below_cloud_veil), 0.0, 1.0);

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
