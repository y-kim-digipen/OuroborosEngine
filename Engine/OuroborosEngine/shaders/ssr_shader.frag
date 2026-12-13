#version 450

layout(location = 0) in vec2 vertexUV;
layout(location = 0) out vec4 outColor;

layout(set = 1, binding = 0) uniform sampler2D color_buffer;
layout(set = 1, binding = 1) uniform sampler2D uv_buffer;

void main()
{
    vec4 color = texture(color_buffer, vertexUV);
    ivec2 size = textureSize(uv_buffer, 0);
    ivec2 pixel = clamp(ivec2(vertexUV * vec2(size)), ivec2(0), size - 1);
    vec4 reflected_uv = texelFetch(uv_buffer, pixel, 0);
    if (reflected_uv.w > 0.0)
    {
        float roughness = clamp(reflected_uv.z, 0.0, 1.0);
        float reflection_weight = reflected_uv.w * (1.0 - roughness);
        vec3 reflected_color = texture(color_buffer, reflected_uv.xy).rgb;
        float travel = length((reflected_uv.xy - vertexUV) * vec2(size));
        float radius = min(roughness * roughness * travel * 0.5, 24.0);
        if (radius > 0.5)
        {
            vec2 offset = vec2(radius) / vec2(size);
            reflected_color *= 4.0;
            reflected_color += texture(color_buffer, clamp(reflected_uv.xy + vec2(offset.x, 0), 0.0, 1.0)).rgb;
            reflected_color += texture(color_buffer, clamp(reflected_uv.xy - vec2(offset.x, 0), 0.0, 1.0)).rgb;
            reflected_color += texture(color_buffer, clamp(reflected_uv.xy + vec2(0, offset.y), 0.0, 1.0)).rgb;
            reflected_color += texture(color_buffer, clamp(reflected_uv.xy - vec2(0, offset.y), 0.0, 1.0)).rgb;
            reflected_color *= 0.125;
        }
        color.rgb = mix(color.rgb, reflected_color, reflection_weight);
    }

    outColor = vec4(color.rgb / (color.rgb + vec3(1.0)), color.a);
}
