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
global uniform float g_fog_wall_near;
global uniform float g_fog_wall_far;
global uniform float g_fog_enabled;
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
global uniform float g_terrain_debug_mode;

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

// 3-octave rotated FBM for crisp organic biome edge breakup (no circles or splatters)
float s1_fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.54;
	v += fog_noise2d(p) * amp;
	p = vec2(p.x * 1.62 - p.y * 1.22, p.x * 1.22 + p.y * 1.62) + vec2(17.3, -11.9);
	amp *= 0.50;
	v += fog_noise2d(p) * amp;
	p = vec2(p.x * 1.62 - p.y * 1.22, p.x * 1.22 + p.y * 1.62) + vec2(-9.7, 23.1);
	amp *= 0.50;
	v += fog_noise2d(p) * amp;
	return v / 0.945;
}

// Shared precision-safe macro treeline limit (1:1 identical between 32-bit GLSL & 64-bit GDScript!)
// Stays >= stage2_y so Stage II rock never bleeds inside Stage I, while rising organically along foothill valleys.
float stage1_treeline_limit(vec2 xz, float stage2_y) {
	float wx = xz.x + sin(xz.y * 0.0085 + 1.1) * 26.0;
	float wz = xz.y + cos(xz.x * 0.0080 - 0.7) * 26.0;
	float w1 = sin(wx * 0.013 + wz * 0.007 + 0.6) * 0.5 + 0.5;
	float w2 = cos(wx * 0.011 - wz * 0.017 + 2.0) * 0.5 + 0.5;
	float w3 = sin(wx * 0.025 + wz * 0.021 - 1.3) * 0.5 + 0.5;
	float blend = w1 * 0.48 + w2 * 0.34 + w3 * 0.18;
	return stage2_y + smoothstep(0.18, 0.86, blend) * 34.0;
}

// Shared deterministic Stage I winding alpine dirt trails (returns vec2(trail_weight, rut_weight))
vec2 stage1_trail_metrics(vec3 wp, float stage2_y) {
	float elev_mask = (1.0 - smoothstep(stage2_y - 10.0, stage2_y + 14.0, wp.y)) * smoothstep(-32.0, -8.0, wp.y);
	if (elev_mask <= 0.001) {
		return vec2(0.0);
	}
	float main_cx = -4.0
		+ sin(wp.z * 0.0042 + 0.35) * 44.0
		+ sin(wp.z * 0.0108 - 1.15) * 19.0
		+ cos(wp.z * 0.0021 + 0.80) * 28.0;
	float main_w = 4.6 + sin(wp.z * 0.017 + 0.6) * 0.85;
	float d_main = abs(wp.x - main_cx) / main_w;

	float west_cx = -165.0
		+ sin(wp.z * 0.0051 - 0.90) * 52.0
		+ cos(wp.z * 0.0124 + 1.40) * 18.0;
	float d_west = abs(wp.x - west_cx) / 3.8;

	float east_cx = 195.0
		+ cos(wp.z * 0.0046 + 1.25) * 48.0
		+ sin(wp.z * 0.0115 - 0.70) * 17.0;
	float d_east = abs(wp.x - east_cx) / 3.8;

	float d_min = min(d_main, min(d_west, d_east));
	if (d_min > 1.55) {
		return vec2(0.0);
	}
	float edge_jit = (fog_noise2d(wp.xz * 0.095 + vec2(2.7, -5.3)) - 0.5) * 0.28;
	float d_eff = d_min + edge_jit;
	float trail_w = (1.0 - smoothstep(0.68, 1.20, d_eff)) * elev_mask;
	float rut_band = exp(-pow((d_min - 0.44) / 0.16, 2.0)) * trail_w;
	return vec2(trail_w, rut_band);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn_raw = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wn_len = length(wn_raw);
	v_world_norm = wn_len > 1e-6 ? wn_raw / wn_len : vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 cam_to_frag = wp - CAMERA_POSITION_WORLD;
	float cam_dist = length(cam_to_frag);

	// Hard circular horizon cutoff matching settings.render_distance so corner clipbox chunks never poke out past fog/slider
	if (u_preview_no_fog < 0.5 && cam_dist > g_render_distance * 1.04) {
		discard;
	}

	vec3 smooth_n = normalize(v_world_norm);

	// Crisp low-poly flat-face normals tuned for Dual Surface Nets uniform facets (v0.59)
	vec3 dpdx_v = dFdx(VERTEX);
	vec3 dpdy_v = dFdy(VERTEX);
	vec3 flat_v = cross(dpdy_v, dpdx_v);
	vec3 flat_n = smooth_n;
	float raw_ndot = 1.0;
	float sliver_safe = 1.0;
	if (length(flat_v) > 1e-10) {
		flat_n = normalize((INV_VIEW_MATRIX * vec4(flat_v, 0.0)).xyz);
		float ndot = dot(flat_n, smooth_n);
		if (ndot < 0.0) {
			flat_n = -flat_n;
			ndot = -ndot;
		}
		raw_ndot = clamp(ndot, 0.0, 1.0);
		// Keep full crispness on clean Surface Nets quads & ridge crests while guarding extreme folds
		sliver_safe = smoothstep(0.45, 0.74, ndot);
		vec3 tang = flat_n - smooth_n * ndot;
		float tang_len = length(tang);
		if (tang_len > 0.47) {
			flat_n = normalize(smooth_n * 0.8827 + (tang / tang_len) * 0.47);
		}
	}

	float poly_amt = clamp(g_poly_faceting, 0.0, 1.0);
	float s1_w = 1.0 - smoothstep(g_stage2_y - 18.0, g_stage2_y + 32.0, wp.y);
	float dist_facet = u_preview_no_fog > 0.5 ? 1.0 : mix(0.50, 1.0, 1.0 - smoothstep(180.0, 360.0, cam_dist));
	float facet_blend = mix(min(0.98, poly_amt * 1.15), min(0.44, poly_amt * 0.50), s1_w) * dist_facet * sliver_safe;
	vec3 wn = normalize(mix(smooth_n, flat_n, facet_blend));

	vec3 cp = wp;
	float ny = smooth_n.y;

	float patch_n = vnoise3(cp * 0.011);
	float grain_n = vnoise3(cp * 0.048 + vec3(3.7, -2.1, 6.4));
	float strata_n = vnoise3(vec3(cp.x * 0.0065, cp.y * 0.036, cp.z * 0.0065));
	float flat_f = smoothstep(0.52, 0.78, ny);

	// Organic altitude warp for harmonious stage transitions
	float stage_warp = (vnoise3(cp * 0.0042 + vec3(7.3, -2.9, 5.1)) - 0.5) * 72.0;
	float s3_w = smoothstep(g_stage3_y - 55.0, g_stage3_y + 55.0, cp.y + stage_warp * 0.75);
	float s4_w = smoothstep(g_stage4_y - 45.0, g_stage4_y + 110.0, cp.y + stage_warp);

	// STAGE II: Warm weathered alpine granite & cool slate cliffs + subtle olive-lichen shelves
	vec3 s2_steep = vec3(0.088, 0.094, 0.110) + vec3(0.042, 0.040, 0.038) * strata_n + (grain_n - 0.5) * 0.014;
	vec3 s2_scree = vec3(0.232, 0.220, 0.202) + vec3(0.038, 0.034, 0.028) * patch_n + (grain_n - 0.5) * 0.014;
	if (s3_w < 0.99) {
		float lichen_n = smoothstep(0.52, 0.74, vnoise3(cp * 0.018 + vec3(8.4, -3.1, 4.9)));
		s2_scree = mix(s2_scree, vec3(0.162, 0.188, 0.130), lichen_n * 0.36 * (1.0 - s3_w));
	}

	// STAGE III: Cold frost-rimed steel-blue granite underlying alpine snowfields
	vec3 s3_steep = vec3(0.082, 0.098, 0.128) + vec3(0.034, 0.040, 0.050) * strata_n + (grain_n - 0.5) * 0.012;
	vec3 s3_scree = vec3(0.195, 0.214, 0.242) + vec3(0.032, 0.038, 0.046) * patch_n + (grain_n - 0.5) * 0.012;

	// STAGE IV: Natural monumental moonlit basalt-slate massif with clean layered strata
	float basalt_band = smoothstep(0.42, 0.70, sin(cp.y * 0.068 + strata_n * 2.8 + patch_n * 2.0) * 0.5 + 0.5);
	vec3 s4_steep = vec3(0.058, 0.070, 0.098) + vec3(0.036, 0.044, 0.062) * basalt_band + (grain_n - 0.5) * 0.012;
	vec3 s4_scree = vec3(0.142, 0.160, 0.200) + vec3(0.042, 0.048, 0.064) * patch_n + (grain_n - 0.5) * 0.012;

	vec3 steep_rock = mix(mix(s2_steep, s3_steep, s3_w), s4_steep, s4_w);
	vec3 scree_rock = mix(mix(s2_scree, s3_scree, s3_w), s4_scree, s4_w);
	// Let darker stratified granite cliff faces emerge clearly on steep 38-55 deg Stage II climbing slopes
	float rock_flat_f = mix(smoothstep(0.56, 0.84, ny), flat_f, s3_w);
	vec3 col = mix(steep_rock, scree_rock, rock_flat_f);
	float green_dom = 0.0;
	float earth_dom = 0.0;
	float trail_dom = 0.0;

	// STAGE I: Preserved v0.66 alpine meadow & winding dirt trails + long, organic Stage I -> II transition
	// (gradual green -> golden-heather -> warm brown earth -> weathered scree -> alpine granite; zero trees on stone!)
	if (cp.y < g_stage2_y + 170.0) {
		float tl_limit = stage1_treeline_limit(cp.xz, g_stage2_y);
		float fbm_edge = s1_fbm(cp.xz * 0.024 + vec2(4.1, -7.3));
		float fbm_detail = s1_fbm(cp.xz * 0.068 + vec2(-8.3, 5.9));
		float edge_jit = (fbm_edge - 0.5) * 18.0 + (fbm_detail - 0.5) * 6.5;

		// Slope-driven geological treeline: flat benches & valleys carry turf/soil higher while steep rock ribs emerge first
		float eff_y = cp.y - (ny - 0.80) * 62.0;
		float above_tl = eff_y - tl_limit + edge_jit;

		float core_s1 = 1.0 - smoothstep(g_stage2_y - 20.0, g_stage2_y - 2.0, cp.y);
		float walk_slope = smoothstep(0.42, 0.70, ny);
		float earth_slope = smoothstep(0.28, 0.62, ny);

		// 0) Subtle warm-dusty foothill patina on lower Stage II stone shelves so brown earth dissolves imperceptibly into granite
		float foothill_warm = (1.0 - smoothstep(g_stage2_y + 18.0, g_stage2_y + 150.0, cp.y + (fbm_edge - 0.5) * 28.0))
			* smoothstep(0.40, 0.80, ny) * (1.0 - core_s1);
		vec3 foothill_patina = mix(vec3(0.186, 0.172, 0.152), vec3(0.168, 0.166, 0.140), fbm_detail);
		col = mix(col, foothill_patina, foothill_warm * 0.52);

		// 1) Long, layered alpine brown-earth -> dusty-tawny -> weathered-scree transition belt connected seamlessly to Stage I
		float earth_zone = max(1.0 - smoothstep(4.0, 58.0, above_tl + (fbm_edge - 0.5) * 12.0), core_s1);
		float earth_w = earth_zone * earth_slope;
		vec3 humic_brown = vec3(0.145, 0.108, 0.076) + vec3(0.024, 0.019, 0.014) * patch_n;
		vec3 warm_loam = vec3(0.205, 0.158, 0.114) + vec3(0.024, 0.018, 0.013) * grain_n;
		vec3 dry_tawny = vec3(0.194, 0.162, 0.130) + vec3(0.022, 0.018, 0.015) * patch_n;
		vec3 weathered_scree = vec3(0.182, 0.172, 0.160) + vec3(0.022, 0.020, 0.016) * fbm_detail;
		float loam_var = s1_fbm(cp.xz * 0.026 + vec2(-5.2, 8.4));
		vec3 alpine_earth = mix(humic_brown, warm_loam, smoothstep(0.26, 0.76, loam_var));
		float tawny_t = smoothstep(-2.0, 26.0, above_tl) * (1.0 - core_s1 * 0.90);
		float scree_edge = smoothstep(14.0, 52.0, above_tl) * (1.0 - core_s1 * 0.92);
		alpine_earth = mix(alpine_earth, dry_tawny, tawny_t * 0.62);
		alpine_earth = mix(alpine_earth, weathered_scree, scree_edge * 0.78);
		col = mix(col, alpine_earth, earth_w * 0.94);

		// 2) Stage I Alpine Meadow (preserved v0.66 palette + long gradual subalpine olive/russet fade into brown earth)
		float grass_zone = max(1.0 - smoothstep(-16.0, 18.0, above_tl + (fbm_edge - 0.5) * 9.0), core_s1);
		float grass_w = grass_zone * walk_slope;
		if (grass_w > 0.005) {
			float spot_gold = smoothstep(0.42, 0.80, fog_noise2d(cp.xz * 0.014 + vec2(4.2, -7.1)));
			float spot_lime = smoothstep(0.32, 0.74, fog_noise2d(cp.xz * 0.018 + vec2(-9.5, 3.8)));
			float spot_russet = smoothstep(0.56, 0.86, fog_noise2d(cp.xz * 0.022 + vec2(11.3, 12.6)));
			float spot_sage = smoothstep(0.30, 0.74, fog_noise2d(cp.xz * 0.015 + vec2(-2.1, -13.4)));

			vec3 deep_spruce = vec3(0.046, 0.116, 0.062);
			vec3 alpine_sage = vec3(0.080, 0.152, 0.112);
			vec3 mountain_moss = vec3(0.094, 0.168, 0.068);
			vec3 frosted_sedge = vec3(0.178, 0.204, 0.126);
			vec3 alpine_heather = vec3(0.164, 0.116, 0.090);

			vec3 meadow_col = mix(deep_spruce, alpine_sage, spot_sage * 0.70);
			meadow_col = mix(meadow_col, mountain_moss, spot_lime * 0.66);
			meadow_col = mix(meadow_col, frosted_sedge, spot_gold * 0.68);
			meadow_col = mix(meadow_col, alpine_heather, spot_russet * 0.52);
			meadow_col = meadow_col * 0.94 + (grain_n - 0.5) * 0.016;

			// Gradual subalpine shift toward olive-sedge & warm russet-heather across the upper treeline belt
			float subalpine_t = smoothstep(-24.0, 14.0, above_tl) * (1.0 - core_s1);
			vec3 subalpine_turf = mix(frosted_sedge * 0.88, alpine_heather, 0.36 + 0.44 * fbm_detail);
			meadow_col = mix(meadow_col, subalpine_turf, subalpine_t * 0.72);

			// Soft organic pine-duff & warm forest earth clearings (FBM-feathered so edges stay natural)
			float clearing_n = s1_fbm(cp.xz * 0.017 + vec2(-11.4, 8.9));
			float clearing_w = smoothstep(0.62, 0.82, clearing_n) * core_s1;
			vec3 duff_earth = mix(humic_brown, warm_loam, 0.35);
			meadow_col = mix(meadow_col, duff_earth, clearing_w * 0.78);

			col = mix(col, meadow_col, grass_w);
			green_dom = grass_w * (1.0 - clearing_w * 0.80) * (1.0 - subalpine_t * 0.55);
			earth_dom = max(earth_w * (1.0 - grass_w), max(clearing_w * grass_w, grass_w * subalpine_t * 0.55));
		} else {
			earth_dom = earth_w;
		}

		// 3) Winding Stage I alpine dirt road / packed gravel expedition trail
		vec2 tr_m = stage1_trail_metrics(cp, g_stage2_y);
		float trail_w = tr_m.x * earth_slope;
		if (trail_w > 0.005) {
			float gravel_n = fog_noise2d(cp.xz * 0.36 + vec2(6.1, -3.4));
			vec3 trail_base = mix(vec3(0.215, 0.168, 0.122), vec3(0.278, 0.228, 0.172), gravel_n * 0.65 + patch_n * 0.35);
			// Subtle compacted wheel-track grooves along the trail
			trail_base = mix(trail_base, vec3(0.155, 0.116, 0.082), tr_m.y * 0.42);
			col = mix(col, trail_base, trail_w * 0.92);
			green_dom *= (1.0 - trail_w * 0.95);
			earth_dom = max(earth_dom, trail_w);
			trail_dom = trail_w;
		}
	}

	// STAGE III Crisp Alpine Snowfields & Cohesive Glacier Ice + STAGE IV Moonlit Basalt & Hoarfrost
	// (Geological slope + strata-driven rock exposure & wind-scoured glacier ice; eliminates splattered cow-spot blobs!)
	float snow_allowed = smoothstep(g_stage3_y - 45.0, g_stage3_y + 12.0, cp.y);
	float snow_mix = 0.0;
	float ice_w = 0.0;
	if (snow_allowed > 0.001) {
		float snow_warp = (vnoise3(cp * 0.0042 + vec3(4.2, -8.1, 2.3)) - 0.5) * 115.0;
		float snow_alt = smoothstep(g_stage3_y - 40.0, g_stage3_y + 96.0, cp.y + snow_warp) * snow_allowed;

		// Crisp geological rock-strata breakup along steep cliff faces (replaces smooth blurred ovals!)
		float cliff_fbm = s1_fbm(vec2(cp.x * 0.024 + cp.z * 0.014, cp.y * 0.048));
		float cliff_strata = (strata_n - 0.5) * 0.11 + (cliff_fbm - 0.5) * 0.13;
		float snow_ny = mix(ny, wn.y, 0.18) + cliff_strata;

		// Snow holds cleanly on walkable/moderate slopes; exposed stratified granite emerges cleanly on steep walls (> ~50 deg)
		float snow_hold_s3 = smoothstep(0.50, 0.62, snow_ny);
		float s3_snow = clamp(snow_alt * snow_hold_s3, 0.0, 1.0);

		float s4_rime = 0.0;
		if (s4_w > 0.005) {
			float rime_band = smoothstep(0.36, 0.66, cliff_fbm);
			s4_rime = clamp(smoothstep(0.56, 0.68, snow_ny) * (0.72 + rime_band * 0.24), 0.0, 0.90);
		}

		snow_mix = mix(s3_snow, s4_rime, s4_w);

		// Subtle wind-swept snow drift modulation so hills & ridges read cleanly in bright sun without blowing out flat white
		float drift_n = s1_fbm(cp.xz * 0.015 + vec2(cp.y * 0.010, -cp.y * 0.008));
		vec3 snow_shadow_tint = vec3(0.71, 0.79, 0.89);
		vec3 snow_lit_tint = vec3(0.84, 0.89, 0.95);
		vec3 s3_snow_col = mix(snow_shadow_tint, snow_lit_tint, smoothstep(0.28, 0.78, drift_n)) + (grain_n - 0.5) * 0.014;
		vec3 s4_rime_col = mix(vec3(0.62, 0.72, 0.86), vec3(0.76, 0.84, 0.94), smoothstep(0.30, 0.78, drift_n)) + (grain_n - 0.5) * 0.012;

		// Subtle frosted rock-to-snow rim blend so exposed granite cliff edges look natural (zero dark ring halo)
		float frost_rim = smoothstep(0.38, 0.58, snow_ny) * (1.0 - snow_mix) * snow_alt;
		col = mix(col, mix(col, s3_snow_col, 0.42), frost_rim * 0.65);
		col = mix(col, mix(s3_snow_col, s4_rime_col, s4_w), snow_mix);

		// Cohesive wind-scoured glacial blue-ice sheets sweeping along upper ridges & glacier chutes (no dark-rimmed blue blobs!)
		float ice_field = s1_fbm(cp.xz * 0.0095 + vec2(11.4, -6.8) + vec2(cp.y * 0.006, 0.0));
		float ice_slope_w = smoothstep(0.34, 0.68, ny) * (1.0 - smoothstep(0.76, 0.92, ny));
		ice_w = smoothstep(0.56, 0.74, ice_field) * snow_alt * ice_slope_w;
		if (ice_w > 0.01) {
			vec3 view_dir_ws = normalize(CAMERA_POSITION_WORLD - wp);
			float fresnel = pow(1.0 - clamp(dot(wn, view_dir_ws), 0.0, 1.0), 2.4);
			vec3 ice_s3 = mix(vec3(0.54, 0.74, 0.89), vec3(0.78, 0.90, 0.97), fresnel * 0.42 + drift_n * 0.28);
			vec3 ice_s4 = mix(vec3(0.30, 0.48, 0.70), vec3(0.58, 0.76, 0.92), fresnel * 0.44 + drift_n * 0.22);
			col = mix(col, mix(ice_s3, ice_s4, s4_w), ice_w * mix(0.68, 0.58, s4_w));
		}
	}

	// Soft natural overhang / cave ceiling granite shading
	float overhang_w = 1.0 - smoothstep(-0.32, 0.06, ny);
	if (overhang_w > 0.01) {
		vec3 cave_rock = mix(vec3(0.064, 0.074, 0.094), vec3(0.046, 0.056, 0.080), s4_w) + grain_n * 0.008;
		col = mix(col, cave_rock, overhang_w * 0.70);
	}

	// Tactile surface detail (richer turf weave & loam/gravel grit in Stage I, clean subtle mineral grain on Stage II-IV rock)
	float tex_on = clamp(g_terrain_tex_enabled, 0.0, 1.0);
	float s1_ground = clamp(max(green_dom, earth_dom), 0.0, 1.0);
	float close_clean = mix(smoothstep(2.5, 10.0, cam_dist), smoothstep(0.5, 2.4, cam_dist), s1_ground);
	float dist_atten = close_clean * mix(0.12, mix(0.36, 0.88, s1_ground), 1.0 - smoothstep(26.0, 195.0, cam_dist)) * tex_on;
	float surface_pat = 0.5;
	if (dist_atten > 0.01 && ice_w < 0.45) {
		vec3 bw = pow(abs(wn), vec3(6.0));
		bw /= max(0.001, bw.x + bw.y + bw.z);
		float det_uv_scale = mix(0.12, 0.22, s1_ground);
		vec3 det_x = texture(u_detail_tex, wp.zy * det_uv_scale).rgb;
		vec3 det_y = texture(u_detail_tex, wp.xz * det_uv_scale).rgb;
		vec3 det_z = texture(u_detail_tex, wp.xy * det_uv_scale).rgb;
		vec3 det = det_x * bw.x + det_y * bw.y + det_z * bw.z;

		float rock_w = clamp((1.0 - flat_f) * (1.0 - s1_ground * 0.75), 0.0, 1.0);
		surface_pat = mix(det.g, det.r, green_dom);
		surface_pat = mix(surface_pat, det.g, trail_dom * 0.85);
		surface_pat = mix(surface_pat, det.b, rock_w * 0.82);
		float grain_str = mix(0.12, mix(0.34, 0.44, max(earth_dom, trail_dom)), s1_ground);
		float shade_mod = 1.0 + (surface_pat - 0.5) * grain_str * dist_atten * (1.0 - snow_mix * 0.78);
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

	// F4 Terrain Diagnostic Inspector overlay (0 = off, 1 = Kink/Fold, 2 = Slope/Overhang, 3 = Chunk/LOD Seams, 4 = Smooth Normals)
	int dbg_mode = int(round(g_terrain_debug_mode));
	vec3 dbg_emit = vec3(0.0);
	if (dbg_mode > 0) {
		// Subtle 2.25m LOD-0 voxel cell grid lines so single-voxel aliasing is immediately visible
		vec3 v_frac = abs(fract(wp / 2.25 + 0.5) - 0.5);
		float v_line = 1.0 - smoothstep(0.025, 0.065, min(min(v_frac.x, v_frac.y), v_frac.z));
		float v_fade = 1.0 - smoothstep(45.0, 140.0, cam_dist);
		float v_grid = v_line * v_fade;
		vec3 dbg_col = col;

		if (dbg_mode == 1) {
			// Mode 1: Normal Kink & Fold Detector (angle between mesh triangle & smooth SDF normal)
			float kink_deg = degrees(acos(clamp(raw_ndot, 0.0, 1.0)));
			vec3 c_clean = vec3(0.14, 0.72, 0.34);
			vec3 c_ridge = vec3(0.95, 0.84, 0.16);
			vec3 c_kink  = vec3(0.96, 0.24, 0.12);
			vec3 c_fold  = vec3(1.00, 0.06, 0.92);
			dbg_col = mix(c_clean, c_ridge, smoothstep(8.0, 18.0, kink_deg));
			dbg_col = mix(dbg_col, c_kink,  smoothstep(18.0, 32.0, kink_deg));
			dbg_col = mix(dbg_col, c_fold,  smoothstep(32.0, 44.0, kink_deg));
			dbg_col = mix(dbg_col, vec3(0.05, 0.07, 0.10), v_grid * 0.42);
		} else if (dbg_mode == 2) {
			// Mode 2: Slope & Overhang Fold Map (highlights pinched overhang lips in bright cyan/magenta)
			vec3 c_walk  = vec3(0.16, 0.74, 0.36);
			vec3 c_scram = vec3(0.92, 0.78, 0.18);
			vec3 c_cliff = vec3(0.94, 0.38, 0.12);
			vec3 c_vert  = vec3(0.10, 0.88, 0.98);
			vec3 c_over  = vec3(1.00, 0.08, 0.82);
			dbg_col = mix(c_over,  c_vert,  smoothstep(-0.14, -0.02, ny));
			dbg_col = mix(dbg_col, c_cliff, smoothstep(0.08,  0.18,  ny));
			dbg_col = mix(dbg_col, c_scram, smoothstep(0.40,  0.50,  ny));
			dbg_col = mix(dbg_col, c_walk,  smoothstep(0.62,  0.70,  ny));
			dbg_col = mix(dbg_col, vec3(0.04, 0.06, 0.08), v_grid * 0.36);
		} else if (dbg_mode == 3) {
			// Mode 3: Chunk & LOD Seam Map (36m LOD0 chunks + 72m LOD1 borders)
			vec3 chk = floor(wp / 36.0);
			float ch_h = hash31(chk + vec3(17.3, 41.7, 83.1));
			float ch_h2 = hash31(chk * 1.7 + vec3(5.1, 29.4, 11.9));
			vec3 chk_tint = vec3(0.28 + 0.56 * ch_h, 0.30 + 0.52 * ch_h2, 0.34 + 0.54 * fract(ch_h + ch_h2));
			vec3 c36_f = abs(fract(wp / 36.0 + 0.5) - 0.5);
			float b36 = 1.0 - smoothstep(0.006, 0.018, min(min(c36_f.x, c36_f.y), c36_f.z));
			vec3 c72_f = abs(fract(wp / 72.0 + 0.5) - 0.5);
			float b72 = 1.0 - smoothstep(0.004, 0.012, min(min(c72_f.x, c72_f.y), c72_f.z));
			dbg_col = mix(chk_tint, vec3(0.08, 0.10, 0.12), v_grid * 0.28);
			dbg_col = mix(dbg_col, vec3(1.0, 0.94, 0.15), b36 * 0.92);
			dbg_col = mix(dbg_col, vec3(0.08, 0.96, 1.0), b72 * 0.95);
		} else {
			// Mode 4: Smooth Normal RGB + Voxel Grid
			dbg_col = smooth_n * 0.5 + 0.5;
			dbg_col = mix(dbg_col, vec3(0.04, 0.05, 0.08), v_grid * 0.40);
		}

		col = dbg_col;
		dbg_emit = dbg_col * 0.44;
	}

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	EMISSION = dbg_emit;
	float base_rough = clamp(mix(0.90, 0.82, snow_mix) + (0.5 - surface_pat) * 0.08 * dist_atten, 0.72, 0.98);
	ROUGHNESS = dbg_mode > 0 ? 0.92 : mix(base_rough, mix(0.38, 0.44, s4_w), ice_w);
	METALLIC = dbg_mode > 0 ? 0.0 : mix(0.01, 0.04, ice_w);
	SPECULAR = dbg_mode > 0 ? 0.05 : mix(mix(0.20, 0.12, green_dom), 0.40, ice_w);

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

		float approach_w = clamp(g_approach_fog, 0.0, 1.0);
		float mist_tex = 0.5;
		if (approach_w > 0.005) {
			float wisp_a = fog_noise2d(wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
			float wisp_b = fog_noise2d(vec2(wp.x * 0.018 - TIME * 0.036, wp.y * 0.022 + wp.z * 0.011));
			mist_tex = wisp_a * 0.62 + wisp_b * 0.38;
		}
		float fog_start_frac = mix(g_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
		float default_start = g_render_distance * fog_start_frac;
		float default_end = g_render_distance * 0.94;
		float wall_blend = clamp(approach_w * 1.15, 0.0, 0.85);
		float fog_start_dist = mix(default_start, min(default_start, g_fog_wall_near), wall_blend) + (mist_tex - 0.5) * 44.0 * approach_w;
		float fog_end_dist = mix(default_end, min(default_end, g_fog_wall_far), wall_blend);
		fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
		float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
		float horizon_fog = pow(ramp_raw, 1.35) * clamp(g_fog_enabled, 0.0, 1.0);

		float below_cloud_veil = g_above_cloud_fog * (1.0 - smoothstep(g_cloud_top - 65.0, g_cloud_top - 4.0, wp.y));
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
		if (dbg_mode > 0) {
			final_fog *= 0.12;
		}
		FOG = vec4(final_fog_col, final_fog);
	}
}
