shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D u_depth_tex : hint_depth_texture, filter_linear_mipmap;

global uniform vec3 g_world_origin;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;
uniform float u_curve_amount = 0.85;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0024;
uniform float u_render_distance = 850.0;

uniform vec3 u_cloud_lit : source_color = vec3(0.97, 0.985, 1.0);
uniform vec3 u_cloud_shadow : source_color = vec3(0.76, 0.84, 0.93);
uniform float u_night_mix = 0.0;
uniform float u_storm_strength = 0.0;
uniform float u_cloud_cover_scale = 0.38;
uniform float u_mist_blend = 0.0;
uniform float u_layer_frac = 0.5;
uniform float u_layer_seed = 0.0;
uniform float u_cloud_top = 1600.0;
uniform float u_b2 = 96.0;
uniform float u_b3 = 800.0;
uniform float u_steepness = 1.0;

varying vec3 v_flat_world_pos;
varying vec3 v_curve_world_pos;
varying float v_swell;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm_cloud(vec2 p, int octaves) {
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	float sum = 0.0;
	float amp = 0.54;
	for (int i = 0; i < octaves; i++) {
		sum += amp * noise2d(p);
		p = rot * p * 2.04 + vec2(13.7, 7.9);
		amp *= 0.50;
	}
	return sum;
}

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_flat_world_pos = world_pos;

	vec2 seed_off = vec2(u_layer_seed * 19.3, -u_layer_seed * 11.7);
	float amp_scale = mix(0.65, 1.45, u_layer_frac);
	vec2 true_xz = world_pos.xz + g_world_origin.xz;
	// Large cumulus domes and low troughs so cloud tops vary noticeably in altitude
	float macro_dome = (fbm_cloud(true_xz * 0.00125 + seed_off * 0.03 + vec2(TIME * 0.009, TIME * 0.004), 2) - 0.5) * 118.0 * amp_scale;
	float med_billow = (noise2d(true_xz * 0.0044 + seed_off * 0.05 + vec2(TIME * 0.022, TIME * 0.008)) - 0.5) * 40.0 * amp_scale;
	float fine_ripple = (noise2d(true_xz * 0.0125 - seed_off * 0.08 - vec2(TIME * 0.034, -TIME * 0.014)) - 0.5) * 14.0;
	float swell = macro_dome + med_billow + fine_ripple;
	world_pos.y += swell;
	v_swell = swell;

	v_curve_world_pos = world_pos;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world_pos, 1.0)).xyz;
}

void fragment() {
	vec3 true_flat_pos = v_flat_world_pos + g_world_origin;
	vec2 seed_uv = vec2(u_layer_seed * 0.137, -u_layer_seed * 0.091);
	vec2 uv = true_flat_pos.xz * 0.00175 + seed_uv;
	vec2 q = vec2(
		fbm_cloud(uv + vec2(TIME * 0.008, 0.0), 2),
		fbm_cloud(uv * 1.15 + vec2(4.2, -TIME * 0.006), 2)
	);
	// Low-warp rounded cumulus puff clusters with genuine open sky gaps between individual clouds
	float macro_island = fbm_cloud(uv * 0.72 + q * 0.28 + vec2(TIME * 0.011, TIME * 0.004), 3);
	float puff_detail = fbm_cloud(uv * 2.15 - vec2(TIME * 0.016, -TIME * 0.008), 2);
	float density_raw = macro_island * 0.74 + puff_detail * 0.26;

	float looking_down = smoothstep(-0.22, 0.20, u_cam_pos.y - v_flat_world_pos.y);
	// Clouds thicken naturally closer to the mountain (more negative Z = deeper into range) while leaving sky gaps out in open air
	float mountain_prox = smoothstep(-900.0, -5600.0, true_flat_pos.z);
	float lo_below = mix(0.60, 0.44, u_cloud_cover_scale) - mountain_prox * 0.14 - u_layer_frac * 0.02;
	// Above clouds (Stage IV): lower strata form deep blanket, top stratum breaks into bright floating cloud tops
	float lo_above = mix(0.28, 0.48, u_layer_frac) - mountain_prox * 0.04;
	float thresh_lo = mix(lo_below, lo_above, looking_down) - u_storm_strength * 0.10;
	float cloud_cover = smoothstep(thresh_lo, min(0.88, thresh_lo + mix(0.24, 0.20, looking_down)), density_raw);

	float layer_shade = mix(0.32, 1.0, u_layer_frac);
	float billow_shade = clamp((cloud_cover * 0.58 + smoothstep(-36.0, 38.0, v_swell) * 0.42) * layer_shade, 0.0, 1.0);
	vec3 cloud_col = mix(u_cloud_shadow, u_cloud_lit, billow_shade);

	// Soft intersection fade where mountain terrain pierces each cloud stratum (reverse-Z near=0.05)
	float terrain_fade = 1.0;
	if (u_cam_pos.y > v_flat_world_pos.y - 240.0) {
		float depth_raw = texture(u_depth_tex, SCREEN_UV).r;
		if (depth_raw > 0.000001) {
			vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
			vec4 view_p = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
			if (abs(view_p.w) > 0.00001) {
				float terrain_depth = -view_p.z / view_p.w;
				float cloud_depth = -VERTEX.z;
				terrain_fade = smoothstep(0.0, 48.0, terrain_depth - cloud_depth);
			}
		}
	}

	vec3 cam_to_frag = v_curve_world_pos - u_cam_pos;
	float cam_dist = length(cam_to_frag);
	float near_fade = smoothstep(32.0, 120.0, cam_dist);
	float far_fade = smoothstep(7600.0, 4400.0, cam_dist);

	// Dissolve shallow horizontal edge-on plane bands below clouds so sheets NEVER form a hard ruler line across Stage II!
	float view_dy = abs(cam_to_frag.y) / max(0.001, cam_dist);
	float grazing_soften = mix(smoothstep(0.09, 0.34, view_dy), 1.0, looking_down * 0.65);

	// Atmospheric perspective + Stage IV above-the-clouds horizon mist
	float v_fog_depth = max(0.0, -VERTEX.z);
	float sky_fog_d = u_fog_density * mix(0.10, 0.30, looking_down);
	float horizon_haze = clamp(1.0 - exp(-sky_fog_d * sky_fog_d * v_fog_depth * v_fog_depth), 0.0, 0.88);
	float above_sea_mist = looking_down * smoothstep(900.0, 3400.0, cam_dist) * mix(0.62, 0.35, u_layer_frac);
	float mist_soften = u_mist_blend * smoothstep(1400.0, 4200.0, cam_dist) * 0.38;
	float cloud_haze = clamp(max(max(horizon_haze, mist_soften), above_sea_mist), 0.0, 0.88);

	ALBEDO = mix(cloud_col, u_fog_color, cloud_haze);

	float layer_opacity_scale = mix(0.72, 0.94, u_layer_frac);
	float lower_opacity = mix(0.0, mix(0.50, 0.84, clamp(u_cloud_cover_scale + mountain_prox * 0.34, 0.0, 1.0)), cloud_cover);
	float upper_opacity = mix(mix(0.45, 0.0, u_layer_frac), 0.88, cloud_cover);
	float base_opacity = mix(lower_opacity, upper_opacity, looking_down) * layer_opacity_scale;

	// When below the clouds, do not render clouds deep inside/behind the mountain, but let them hug & wrap the front flanks
	float inv_steep = 1.0 / max(0.45, u_steepness);
	float cy = true_flat_pos.y;
	float mtn_z = -u_b2 * 12.40 * inv_steep - (u_b3 - u_b2) * 2.35 * inv_steep - (min(cy, u_cloud_top) - u_b3) * 1.78 * inv_steep;
	if (cy > u_cloud_top) {
		mtn_z -= (cy - u_cloud_top) * 1.38 * inv_steep;
	}
	// Soft organic cloud-warped occlusion against mountain waist (ZERO straight horizontal ruler line across the sky!)
	float mtn_warp = (macro_island - 0.5) * 1200.0 + (puff_detail - 0.5) * 480.0;
	float in_front_of_mtn = smoothstep(mtn_z - 950.0, mtn_z + 950.0, true_flat_pos.z + mtn_warp);
	float mtn_occlude = mix(in_front_of_mtn, 1.0, smoothstep(-140.0, 40.0, (u_cam_pos.y + g_world_origin.y) - u_cloud_top));

	ALPHA = clamp(base_opacity * terrain_fade * near_fade * far_fade * grazing_soften * mtn_occlude, 0.0, 0.88);
}
