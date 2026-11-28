shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 u_albedo : source_color = vec3(1.0);
uniform float u_roughness = 0.9;
uniform float u_metallic = 0.0;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;
uniform float u_curve_amount = 0.85;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0042;

varying vec3 v_curve_world_pos;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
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
	ALBEDO = u_albedo * COLOR.rgb;
	ROUGHNESS = u_roughness;
	METALLIC = u_metallic;

	vec2 frag_to_cam_xz = v_curve_world_pos.xz - u_cam_pos.xz;
	float horiz_len = length(frag_to_cam_xz);
	float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, u_cam_right)) / horiz_len : 0.0;
	float angle_weight = smoothstep(u_side_fog_start_angle, 0.94, abs_sin_angle);
	float v_fog_depth = -VERTEX.z;
	float dist_fade = smoothstep(24.0, 96.0, v_fog_depth) * smoothstep(18.0, 72.0, horiz_len);
	float side_boost = angle_weight * angle_weight * dist_fade * u_side_fog_strength;
	float eff_depth = v_fog_depth * (1.0 + side_boost * 1.15);
	float fog_factor = 1.0 - exp(-u_fog_density * u_fog_density * eff_depth * eff_depth);
	FOG = vec4(u_fog_color, clamp(fog_factor, 0.0, 1.0));
}
