shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Required by Zylann's VoxelMesherTransvoxel for seamless zero-crack LOD transitions
uniform int u_transition_mask;

// Preview studio overrides (0.0 in live game)
uniform float u_preview_no_fog = 0.0;
uniform float u_slope_heatmap = 0.0;

// Live global atmosphere & stage uniforms (automatically shared across all instanced VoxelLodTerrain chunks!)
global uniform vec3 g_cam_pos;
global uniform vec2 g_cam_right;
global uniform float g_side_fog_strength;
global uniform float g_side_fog_start_angle;
global uniform vec4 g_fog_color : source_color;
global uniform float g_fog_density;
global uniform float g_render_distance;
global uniform float g_horizon_fade_start;
global uniform float g_approach_fog;
global uniform vec4 g_sky_top_color : source_color;
global uniform float g_sky_curve;
global uniform vec4 g_mist_lit_color : source_color;
global uniform vec4 g_mist_shadow_color : source_color;
global uniform float g_cloud_top;
global uniform float g_above_cloud_fog;
global uniform float g_night_mix;
global uniform float g_stage2_y;
global uniform float g_stage3_y;
global uniform float g_stage4_y;
global uniform float g_terrain_tex_enabled;
global uniform float g_poly_faceting;

uniform sampler2D u_detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_norm;

float get_transvoxel_secondary_factor(int idata) {
	int cell_border_mask = (idata >> 0) & 63;
	int vertex_border_mask = (idata >> 8) & 63;
	int m = u_transition_mask & cell_border_mask;
	float t = float(m != 0);
	t *= float((vertex_border_mask & ~u_transition_mask) == 0);
	return t;
}

vec3 get_transvoxel_position(vec3 vertex_pos, vec4 fdata) {
	int idata = floatBitsToInt(fdata.a);
	float secondary_factor = get_transvoxel_secondary_factor(idata);
	vec3 secondary_position = fdata.xyz;
	vec3 pos = mix(vertex_pos, secondary_position, secondary_factor);

	int itransition = (idata >> 16) & 0xff;
	float transition_cull = float(itransition == 0 || (itransition & u_transition_mask) != 0);
	pos *= transition_cull;
	return pos;
}

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm2(vec3 p) {
	return vnoise3(p) * 0.65 + vnoise3(p * 2.07 + vec3(5.2, 1.3, 8.7)) * 0.35;
}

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
	VERTEX = get_transvoxel_position(VERTEX, CUSTOM0);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 cam_to_frag = wp - CAMERA_POSITION_WORLD;
	float cam_dist = length(cam_to_frag);
	vec3 smooth_n = normalize(v_world_norm);

	// Crisp Astroneer-style low-poly sculptural faceting in Stages II-IV (gentle smoothing in Stage I meadow)
	vec3 dpdx = dFdx(wp);
	vec3 dpdy = dFdy(wp);
	vec3 flat_raw = cross(dpdy, dpdx);
	vec3 flat_n = length(flat_raw) > 1e-6 ? normalize(flat_raw) : smooth_n;
	if (dot(flat_n, smooth_n) < 0.0) {
		flat_n = -flat_n;
	}
	float poly_amt = clamp(g_poly_faceting, 0.0, 1.0);
	float s1_w = 1.0 - smoothstep(g_stage2_y - 14.0, g_stage2_y + 24.0, wp.y);
	float dist_facet = smoothstep(820.0, 520.0, cam_dist);
	float facet_blend = mix(poly_amt, min(0.32, poly_amt * 0.38), s1_w) * dist_facet;
	vec3 wn = normalize(mix(smooth_n, flat_n, facet_blend));

	float patch_n = fbm2(wp * 0.015);
	float grain_n = fbm2(wp * 0.075 + vec3(3.7, -2.1, 6.4));
	float strata_n = fbm2(vec3(wp.x * 0.008, wp.y * 0.048, wp.z * 0.008));

	// Keep material biome cutoffs cohesive (25% faceted + 75% smooth) so snow & rock never polka-dot
	float ny = mix(smooth_n.y, wn.y, 0.25);
	float flat_f = smoothstep(0.44, 0.70, ny);

	// Base stylized granite & scree palette (Stages II-IV): clear walkable paths vs dark cliff bastions
	vec3 steep_rock = vec3(0.044, 0.050, 0.064) + vec3(0.032, 0.035, 0.042) * strata_n + (grain_n - 0.5) * 0.012;
	vec3 scree_rock = vec3(0.162, 0.166, 0.175) + vec3(0.038, 0.040, 0.044) * patch_n + (grain_n - 0.5) * 0.012;
	vec3 col = mix(steep_rock, scree_rock, flat_f);
	float green_dom = 0.0;

	// Stage I Cold Northern Alpine Meadow + Treeline slate-soil transition
	if (wp.y < g_stage2_y + 115.0) {
		float soil_warp = (fbm2(wp * 0.0055 + vec3(3.1, -1.7, 1.4)) - 0.5) * 58.0;
		float soil_y = wp.y + soil_warp + (grain_n - 0.5) * 10.0;

		float grass_zone = 1.0 - smoothstep(g_stage2_y - 24.0, g_stage2_y + 18.0, soil_y);
		float grass_w = grass_zone * smoothstep(0.42, 0.78, ny);

		float dirt_in = smoothstep(g_stage2_y - 30.0, g_stage2_y - 4.0, soil_y);
		float dirt_out = 1.0 - smoothstep(g_stage2_y + 14.0, g_stage2_y + 56.0, soil_y);
		float dirt_w = dirt_in * dirt_out * smoothstep(0.34, 0.72, ny) * (1.0 - grass_w * 0.85);

		vec3 slate_soil = vec3(0.105, 0.094, 0.080) + vec3(0.026, 0.022, 0.018) * patch_n;
		col = mix(col, slate_soil, dirt_w);

		vec3 moss_green = vec3(0.060, 0.128, 0.068) + vec3(0.036, 0.044, 0.024) * patch_n;
		vec3 sedge_gold = vec3(0.118, 0.136, 0.076);
		float sun_patch = smoothstep(0.34, 0.75, fbm2(wp * 0.013 + vec3(-4.2, 2.1, 6.7)));
		vec3 meadow_col = mix(moss_green, sedge_gold, sun_patch * 0.52) + (grain_n - 0.5) * 0.012;

		float clearing_n = fbm2(wp * 0.018 + vec3(-11.4, 6.3, 8.9));
		float clearing_w = smoothstep(0.58, 0.74, clearing_n) * (1.0 - smoothstep(g_stage2_y - 14.0, g_stage2_y + 4.0, wp.y));
		meadow_col = mix(meadow_col, vec3(0.100, 0.084, 0.065), clearing_w * 0.72);

		col = mix(col, meadow_col, grass_w);
		green_dom = grass_w;
	}

	// Stage III-IV Alpine Snowdrifts & Crystalline Glacial Blue Ice
	float snow_allowed = smoothstep(g_stage3_y - 36.0, g_stage3_y + 8.0, wp.y);
	float snow_mix = 0.0;
	float ice_w = 0.0;
	if (snow_allowed > 0.001) {
		float snow_warp = (fbm2(wp * 0.0045 + vec3(4.2, -8.1, 2.3)) - 0.5) * 110.0;
		float snow_alt = smoothstep(g_stage3_y - 36.0, g_stage3_y + 92.0, wp.y + snow_warp) * snow_allowed;
		float snow_hold = smoothstep(0.32, 0.64, ny);
		snow_mix = clamp(snow_alt * snow_hold * (0.85 + patch_n * 0.24), 0.0, 1.0);
		vec3 snow_col = vec3(0.84, 0.90, 0.97) + (grain_n - 0.5) * 0.018;
		col = mix(col, snow_col, snow_mix);

		// Sharp-edged crystalline glacial blue ice restricted strictly to steep frozen faces (not overhangs or flat plateaus)
		float ice_n = fbm2(wp * 0.014 + vec3(14.2, 0.0, -7.1));
		float ice_thresh = mix(0.64, 0.57, smoothstep(g_stage4_y - 30.0, g_stage4_y + 60.0, wp.y));
		float ice_wall = smoothstep(0.62, 0.36, ny) * smoothstep(-0.08, 0.14, ny);
		ice_w = smoothstep(ice_thresh - 0.016, ice_thresh + 0.016, ice_n) * snow_allowed * ice_wall * (1.0 - snow_mix * 0.85);
		if (ice_w > 0.01) {
			vec3 view_dir_ws = normalize(CAMERA_POSITION_WORLD - wp);
			float fresnel = pow(1.0 - clamp(dot(wn, view_dir_ws), 0.0, 1.0), 3.0);
			vec3 ice_col = mix(vec3(0.16, 0.45, 0.72), vec3(0.68, 0.88, 0.98), fresnel * 0.55 + patch_n * 0.18);
			col = mix(col, ice_col, ice_w * 0.90);
		}
	}

	// Overhang / Cave ceiling dark cool granite shading
	float overhang_w = smoothstep(0.06, -0.35, ny);
	if (overhang_w > 0.01) {
		vec3 cave_rock = vec3(0.036, 0.042, 0.054) + grain_n * 0.012;
		col = mix(col, cave_rock, overhang_w * 0.85);
	}

	// Crisp 3D triplanar surface grain (zero vertical-wall normal smearing or low-res stretched edges!)
	float tex_on = clamp(g_terrain_tex_enabled, 0.0, 1.0);
	float dist_atten = mix(0.25, 0.85, smoothstep(260.0, 18.0, cam_dist)) * tex_on;
	float surface_pat = 0.5;
	if (tex_on > 0.5 && ice_w < 0.5) {
		vec3 bw = pow(abs(wn), vec3(6.0));
		bw /= max(0.001, bw.x + bw.y + bw.z);
		vec3 det_x = texture(u_detail_tex, wp.zy * 0.16).rgb;
		vec3 det_y = texture(u_detail_tex, wp.xz * 0.16).rgb;
		vec3 det_z = texture(u_detail_tex, wp.xy * 0.16).rgb;
		vec3 det = det_x * bw.x + det_y * bw.y + det_z * bw.z;

		float rock_w = clamp(1.0 - flat_f, 0.0, 1.0);
		surface_pat = mix(det.g, det.r, green_dom);
		surface_pat = mix(surface_pat, det.b, rock_w * 0.85);
		float shade_mod = 1.0 + (surface_pat - 0.5) * 0.20 * dist_atten * (1.0 - snow_mix * 0.65);
		col *= shade_mod;
	}

	// Terrain Lab walkability slope heatmap overlay (0 = off in game)
	if (u_slope_heatmap > 0.5) {
		vec3 col_walk = vec3(0.22, 0.74, 0.36);
		vec3 col_scramble = vec3(0.86, 0.62, 0.18);
		vec3 col_cliff = vec3(0.80, 0.22, 0.22);
		vec3 heat = mix(col_cliff, col_scramble, smoothstep(0.38, 0.50, ny));
		heat = mix(heat, col_walk, smoothstep(0.64, 0.74, ny));
		col = mix(col, heat, 0.62);
	}

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	float base_rough = clamp(mix(0.88, 0.80, snow_mix) + (0.5 - surface_pat) * 0.14 * dist_atten, 0.68, 0.98);
	ROUGHNESS = mix(base_rough, 0.18, ice_w);
	METALLIC = mix(0.02, 0.08, ice_w);
	SPECULAR = mix(mix(0.24, 0.14, green_dom), 0.74, ice_w);

	// Skip atmospheric fog inside the isolated Terrain Lab 3D preview viewport
	if (u_preview_no_fog > 0.5) {
		FOG = vec4(0.0);
	} else {
		vec2 frag_to_cam_xz = cam_to_frag.xz;
		float horiz_len = length(frag_to_cam_xz);
		float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, g_cam_right)) / horiz_len : 0.0;
		float angle_weight = smoothstep(g_side_fog_start_angle, 0.94, abs_sin_angle);
		float dist_fade = smoothstep(24.0, 96.0, cam_dist) * smoothstep(18.0, 72.0, horiz_len);
		float side_boost = angle_weight * angle_weight * dist_fade * g_side_fog_strength;

		float eff_depth = cam_dist * (1.0 + side_boost * 1.05);
		float base_fog = 1.0 - exp(-g_fog_density * g_fog_density * eff_depth * eff_depth);

		float wisp_a = fog_noise2d(wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
		float wisp_b = fog_noise2d(vec2(wp.x * 0.018 - TIME * 0.036, wp.y * 0.022 + wp.z * 0.011));
		float mist_tex = wisp_a * 0.62 + wisp_b * 0.38;

		float approach_w = clamp(g_approach_fog, 0.0, 1.0);
		float fog_start_frac = mix(g_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
		float fog_start_dist = g_render_distance * fog_start_frac + (mist_tex - 0.5) * 44.0 * approach_w;
		float fog_end_dist = g_render_distance * 0.94;
		fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
		float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
		float horizon_fog = pow(ramp_raw, 1.35) * smoothstep(0.0, 0.00025, g_fog_density);

		float below_cloud_veil = g_above_cloud_fog * smoothstep(g_cloud_top - 4.0, g_cloud_top - 65.0, wp.y);
		float final_fog = clamp(max(max(base_fog, horizon_fog), below_cloud_veil), 0.0, 1.0);

		vec3 view_dir = normalize(cam_to_frag);
		float sky_t = 0.0;
		if (view_dir.y > 0.0) {
			float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
			sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, g_sky_curve)), 0.0, 1.0);
		}
		vec3 sky_match_col = mix(g_fog_color.rgb, g_sky_top_color.rgb, sky_t);

		vec3 mist_col = mix(g_mist_shadow_color.rgb, g_mist_lit_color.rgb, clamp(mist_tex * 1.10 - 0.05, 0.0, 1.0));
		vec3 base_fog_col = mix(g_fog_color.rgb, mist_col, clamp(approach_w * 0.24, 0.0, 0.24));
		base_fog_col = mix(base_fog_col, vec3(0.09, 0.14, 0.26), below_cloud_veil * 0.78);

		vec3 horizon_haze_col = mix(g_fog_color.rgb, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
		horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.35, 0.85, g_night_mix));

		vec3 final_fog_col = mix(base_fog_col, horizon_haze_col, horizon_fog);
		FOG = vec4(final_fog_col, final_fog);
	}
}
