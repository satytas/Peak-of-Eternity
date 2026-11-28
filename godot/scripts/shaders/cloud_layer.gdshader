shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D u_depth_tex : hint_depth_texture, filter_linear_mipmap;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;
uniform float u_curve_amount = 0.85;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0038;
uniform float u_render_distance = 850.0;

uniform vec3 u_cloud_lit : source_color = vec3(0.97, 0.985, 1.0);
uniform vec3 u_cloud_shadow : source_color = vec3(0.76, 0.84, 0.93);
uniform float u_night_mix = 0.0;
uniform float u_storm_strength = 0.0;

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

float fbm_cloud(vec2 p) {
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	float sum = 0.0;
	float amp = 0.52;
	for (int i = 0; i < 4; i++) {
		sum += amp * noise2d(p);
		p = rot * p * 2.04 + vec2(13.7, 7.9);
		amp *= 0.50;
	}
	return sum;
}

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_flat_world_pos = world_pos;

	float swell = (noise2d(world_pos.xz * 0.0085 + vec2(TIME * 0.028, TIME * 0.010)) - 0.5) * 14.0;
	swell += (noise2d(world_pos.xz * 0.021 - vec2(TIME * 0.045, -TIME * 0.018)) - 0.5) * 5.5;
	world_pos.y += swell;
	v_swell = swell;

	vec2 to_cam_xz = world_pos.xz - u_cam_pos.xz;
	float side_signed = dot(to_cam_xz, u_cam_right);
	float side_abs = max(0.0, abs(side_signed) - 14.0);
	float curve_z = min(side_abs * side_abs * 0.00028 * u_curve_amount, 42.0);
	float curve_y = min(side_abs * side_abs * 0.00010 * u_curve_amount, 16.0);
	world_pos.xz += u_cam_fwd * curve_z;
	world_pos.y -= curve_y;

	v_curve_world_pos = world_pos;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world_pos, 1.0)).xyz;
}

void fragment() {
	vec2 uv = v_flat_world_pos.xz * 0.0052;
	vec2 q = vec2(
		fbm_cloud(uv + vec2(TIME * 0.013, 0.0)),
		fbm_cloud(uv * 1.18 + vec2(4.2, -TIME * 0.009))
	);
	float main_fbm = fbm_cloud(uv + q * 1.35 + vec2(TIME * 0.020, TIME * 0.006));
	float fine_fbm = fbm_cloud(uv * 2.55 - vec2(TIME * 0.032, -TIME * 0.014));
	float density_raw = main_fbm * 0.72 + fine_fbm * 0.28;

	// Soft continuous foggy cloud blanket with misty billows and airy breaks
	float cloud_cover = smoothstep(0.20, 0.78, density_raw + u_storm_strength * 0.14);
	float billow_shade = clamp(cloud_cover * 0.68 + smoothstep(-6.0, 6.0, v_swell) * 0.32, 0.0, 1.0);
	vec3 cloud_col = mix(u_cloud_shadow, u_cloud_lit, billow_shade);

	// Soft intersection fade where mountain ridges pierce the cloud sea
	float terrain_fade = 1.0;
	float depth_raw = texture(u_depth_tex, SCREEN_UV).r;
	if (depth_raw > 0.0001) {
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
		vec4 view_p = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
		if (abs(view_p.w) > 0.00001) {
			float terrain_depth = -view_p.z / view_p.w;
			float cloud_depth = -VERTEX.z;
			terrain_fade = smoothstep(0.0, 28.0, terrain_depth - cloud_depth);
		}
	}

	float cam_dist = length(v_curve_world_pos - u_cam_pos);
	float near_fade = smoothstep(22.0, 88.0, cam_dist);
	float far_fade = smoothstep(u_render_distance * 0.99, u_render_distance * 0.72, cam_dist);

	// Exponential horizon + peripheral side-mist fog matching mountain terrain shader
	vec2 frag_to_cam_xz = v_curve_world_pos.xz - u_cam_pos.xz;
	float horiz_len = length(frag_to_cam_xz);
	float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, u_cam_right)) / horiz_len : 0.0;
	float angle_weight = smoothstep(u_side_fog_start_angle, 0.94, abs_sin_angle);
	float v_fog_depth = -VERTEX.z;
	float dist_fade = smoothstep(24.0, 96.0, v_fog_depth);
	float horiz_fade = smoothstep(42.0, 175.0, horiz_len);
	float side_boost = angle_weight * angle_weight * dist_fade * horiz_fade * u_side_fog_strength;
	float eff_depth = v_fog_depth * (1.0 + side_boost * 1.15);
	float fog_factor = clamp(1.0 - exp(-u_fog_density * u_fog_density * eff_depth * eff_depth), 0.0, 1.0);

	ALBEDO = mix(cloud_col, u_fog_color, fog_factor);

	// Looking from below (Stages I-III): airy foggy canopy; from above (Stage IV): rich sea of clouds
	float looking_down = smoothstep(-0.18, 0.18, u_cam_pos.y - v_flat_world_pos.y);
	float base_opacity = mix(mix(0.16, 0.78, cloud_cover), mix(0.36, 0.92, cloud_cover), looking_down);
	base_opacity = mix(base_opacity, max(base_opacity, 0.88), fog_factor * 0.75);
	ALPHA = clamp(base_opacity * terrain_fade * near_fade * far_fade, 0.0, 0.95);
}
