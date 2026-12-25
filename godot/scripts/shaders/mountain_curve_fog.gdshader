shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D u_detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_terrain_tex_enabled = 1.0;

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
uniform float u_stage2_y = 96.0;

global uniform vec3 g_world_origin;

varying vec3 v_raw_world_pos;
varying vec3 v_world_norm;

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
	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 cam_to_frag = v_raw_world_pos - u_cam_pos;
	float cam_dist = length(cam_to_frag);

	// Dual-scale rotated procedural alpine turf / loam / granite micro-texture (zero tiling seams!)
	vec3 true_wp = v_raw_world_pos + g_world_origin;
	vec2 uv_near = true_wp.xz * 0.16;
	vec2 uv_far = mat2(vec2(0.798, -0.602), vec2(0.602, 0.798)) * (true_wp.xz * 0.046);
	vec3 det_a = texture(u_detail_tex, uv_near).rgb;
	vec3 det_b = texture(u_detail_tex, uv_far).rgb;

	// Blend turf fibrous detail (R), earth/gravel grit (G), and granite cracks (B) by surface character & slope
	float flat_w = smoothstep(0.45, 0.85, v_world_norm.y);
	float green_dom = clamp((COLOR.g - COLOR.r) * 7.0, 0.0, 1.0) * flat_w;
	float rock_w = clamp(1.0 - flat_w, 0.0, 1.0);
	float turf_tex = mix(det_b.r, det_a.r, smoothstep(140.0, 18.0, cam_dist));
	float soil_tex = mix(det_b.g, det_a.g, smoothstep(120.0, 16.0, cam_dist));
	float rock_tex = mix(det_b.b, det_a.b, smoothstep(160.0, 22.0, cam_dist));

	// Keep subtle alpine turf texture visible even at 200-450m so distant grass cutoff blends invisibly!
	float tex_on = clamp(u_terrain_tex_enabled, 0.0, 1.0);
	float dist_atten = mix(0.45, 1.0, smoothstep(320.0, 20.0, cam_dist)) * tex_on;
	float surface_pat = mix(soil_tex, turf_tex, green_dom);
	surface_pat = mix(surface_pat, rock_tex, rock_w * 0.85);
	float shade_mod = 1.0 + (surface_pat - 0.5) * 0.58 * dist_atten;

	// Subtle cool-to-mossy macro tonal drift so meadows look organic and layered
	float macro_drift = fog_noise2d(true_wp.xz * 0.026 + vec2(3.7, -5.2));
	vec3 macro_tint = mix(vec3(1.0), mix(vec3(0.90, 0.95, 1.00), vec3(1.08, 1.05, 0.96), macro_drift), tex_on);

	ALBEDO = clamp(COLOR.rgb * shade_mod * macro_tint, vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(0.88 + (0.5 - surface_pat) * 0.24 * dist_atten, 0.72, 0.98);
	METALLIC = 0.02;
	SPECULAR = mix(0.24, 0.14, green_dom);

	// World-space procedural normal perturbation for crisp sunlight-grazing terrain texture
	vec3 n_tex_a = texture(u_normal_tex, uv_near).rgb * 2.0 - 1.0;
	vec3 n_tex_b = texture(u_normal_tex, uv_far).rgb * 2.0 - 1.0;
	vec3 n_blend = normalize(mix(n_tex_b, n_tex_a, smoothstep(120.0, 14.0, cam_dist)));
	float bump_str = mix(0.48, 0.78, rock_w) * smoothstep(200.0, 12.0, cam_dist) * tex_on;
	vec3 t_x = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	vec3 t_z = normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
	NORMAL = normalize(NORMAL + (t_x * n_blend.x + t_z * n_blend.y) * bump_str);

	vec2 frag_to_cam_xz = cam_to_frag.xz;
	float horiz_len = length(frag_to_cam_xz);
	float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, u_cam_right)) / horiz_len : 0.0;
	float angle_weight = smoothstep(u_side_fog_start_angle, 0.94, abs_sin_angle);
	float dist_fade = smoothstep(24.0, 96.0, cam_dist) * smoothstep(18.0, 72.0, horiz_len);
	float side_boost = angle_weight * angle_weight * dist_fade * u_side_fog_strength;

	float eff_depth = cam_dist * (1.0 + side_boost * 1.05);
	float base_fog = 1.0 - exp(-u_fog_density * u_fog_density * eff_depth * eff_depth);

	float wisp_a = fog_noise2d(true_wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
	float wisp_b = fog_noise2d(vec2(true_wp.x * 0.018 - TIME * 0.036, true_wp.y * 0.022 + true_wp.z * 0.011));
	float mist_tex = wisp_a * 0.62 + wisp_b * 0.38;

	// One continuous, monotonic distance fog ramp ending strictly inside streamed chunk radius (0.92 * render_distance)
	float approach_w = clamp(u_approach_fog, 0.0, 1.0);
	float fog_start_frac = mix(u_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
	float fog_start_dist = u_render_distance * fog_start_frac + (mist_tex - 0.5) * 44.0 * approach_w;
	float fog_end_dist = u_render_distance * 0.94;
	fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
	float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
	float horizon_fog = pow(ramp_raw, 1.35) * smoothstep(0.0, 0.00025, u_fog_density);

	// Above the clouds (Stage IV): softly hide terrain below cloud deck in midnight misty veil
	float below_cloud_veil = u_above_cloud_fog * smoothstep(u_cloud_top - 4.0, u_cloud_top - 65.0, true_wp.y);

	float final_fog = clamp(max(max(base_fog, horizon_fog), below_cloud_veil), 0.0, 1.0);

	vec3 view_dir = normalize(cam_to_frag);
	float sky_t = 0.0;
	if (view_dir.y > 0.0) {
		float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
		sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, u_sky_curve)), 0.0, 1.0);
	}
	vec3 sky_match_col = mix(u_fog_color, u_sky_top_color, sky_t);

	// Shared horizon handoff color matching DistantMountainLOD pixel-for-pixel at 0.92 * render_distance
	vec3 mist_col = mix(u_mist_shadow_color, u_mist_lit_color, clamp(mist_tex * 1.10 - 0.05, 0.0, 1.0));
	vec3 base_fog_col = mix(u_fog_color, mist_col, clamp(approach_w * 0.24, 0.0, 0.24));
	base_fog_col = mix(base_fog_col, vec3(0.09, 0.14, 0.26), below_cloud_veil * 0.78);

	vec3 horizon_haze_col = mix(u_fog_color, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
	horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.35, 0.85, u_night_mix));

	vec3 final_fog_col = mix(base_fog_col, horizon_haze_col, horizon_fog);
	FOG = vec4(final_fog_col, final_fog);
}
