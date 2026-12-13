const float PI = 3.1415926535897932384626433832795;

#define POINT_LIGHT 0
#define SPOT_LIGHT 1
#define DIRECTIONAL_LIGHT 2

struct Light
{
    vec3 pos;
    float cutoff;
    vec3 diffuse;
    float out_cutoff;
    vec3 dir;
    float falloff;
    int type; // 0 = point, 1 = spot, 2 = directional
};

layout(set = 0, binding = 1) uniform light_data {
    Light lights[20];
    int num_lights;
} light_ubo;

layout(set = 2, binding = 0) uniform sampler2D viewPosBuffer;
layout(set = 2, binding = 1) uniform sampler2D normalBuffer;
layout(set = 2, binding = 2) uniform sampler2D albedoBuffer;
layout(set = 2, binding = 3) uniform sampler2D emissiveBuffer;
layout(set = 2, binding = 4) uniform sampler2D metalRoughnessAoBuffer;

layout(location = 0) in vec2 vertexUV;

float DistributionGGX(vec3 N, vec3 H, float roughness)
{
    float clampedRoughness = max(roughness, 0.045);
    float a      = clampedRoughness * clampedRoughness;
    float a2     = a*a;
    float NdotH  = clamp(dot(N, H), 0.0f, 1.0f);
    float NdotH2 = NdotH*NdotH;
    
    float num   = a2;
    float denom = (1.0 - NdotH2) + NdotH2 * a2;
    denom = PI * denom * denom;
    
    return num / denom;
}

float GeometrySchlickGGX(float NdotV, float roughness)
{
    float r = (roughness + 1.0);
    float k = (r*r) / 8.0;

    float num   = NdotV;
    float denom = NdotV * (1.0 - k) + k;
    
    return num / denom;
}

float GeometrySmith(vec3 N, vec3 V, vec3 L, float roughness)
{
    float NdotV = clamp(dot(N, V), 0.0f, 1.0f);
    float NdotL = clamp(dot(N, L), 0.0f, 1.0f);
    float ggx2  = GeometrySchlickGGX(NdotV, roughness);
    float ggx1  = GeometrySchlickGGX(NdotL, roughness);
    
    return ggx1 * ggx2;
}

vec3 FresnelSchlick(float cosTheta, vec3 F0)
{
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

precision highp float;

// Positive depth increases away from the camera.
float SSRDepthDelta(vec2 uv, ivec2 size, float ray_depth)
{
    ivec2 pixel = ivec2(uv * vec2(size));
    float scene_depth = -texelFetch(viewPosBuffer, pixel, 0).z;
    return scene_depth > 0.0 ? ray_depth - scene_depth : -ray_depth;
}

vec4 SSR_raycast(vec3 view_pos, vec3 normal)
{
    const float near_clip = 0.01;
    const int max_steps = 512;
    float surface_depth = -view_pos.z;
    if (surface_depth <= near_clip)
        return vec4(0.0);

    vec3 direction = reflect(normalize(view_pos), normal);
    vec3 start = view_pos + normal * max(0.015, surface_depth * 0.001);
    float ray_length = max(30.0, surface_depth * 3.0);
    if (direction.z > 0.0)
        ray_length = min(ray_length, (-near_clip - start.z) / direction.z);
    if (ray_length <= 0.0)
        return vec4(0.0);

    vec4 start_clip = global_ubo.projection * vec4(start, 1.0);
    vec4 end_clip = global_ubo.projection * vec4(start + direction * ray_length, 1.0);
    if (min(start_clip.w, end_clip.w) <= 0.0)
        return vec4(0.0);

    vec2 start_uv = start_clip.xy / start_clip.w * 0.5 + 0.5;
    vec2 end_uv = end_clip.xy / end_clip.w * 0.5 + 0.5;
    vec2 uv_delta = end_uv - start_uv;
    float start_inverse_depth = 1.0 / start_clip.w;
    float end_inverse_depth = 1.0 / end_clip.w;
    ivec2 size = textureSize(viewPosBuffer, 0);
    vec2 pixel_delta = abs(uv_delta) * vec2(size);
    float pixel_length = max(pixel_delta.x, pixel_delta.y);
    if (pixel_length <= 2.0)
        return vec4(0.0);

    float step_size = 1.5 / pixel_length;
    float previous_t = 0.0;
    float previous_delta = 0.0;
    for (int step = 2; step <= max_steps; ++step)
    {
        float t = float(step) * step_size;
        vec2 uv = start_uv + uv_delta * t;
        if (t > 1.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0))))
            break;

        float ray_depth = 1.0 / mix(start_inverse_depth, end_inverse_depth, t);
        float delta = SSRDepthDelta(uv, size, ray_depth);
        if (previous_delta < 0.0 && delta >= 0.0)
        {
            float front = previous_t;
            float behind = t;
            for (int refine = 0; refine < 5; ++refine)
            {
                float midpoint = (front + behind) * 0.5;
                vec2 sample_uv = start_uv + uv_delta * midpoint;
                float sample_depth = 1.0 / mix(start_inverse_depth, end_inverse_depth, midpoint);
                if (SSRDepthDelta(sample_uv, size, sample_depth) < 0.0)
                    front = midpoint;
                else
                    behind = midpoint;
            }

            vec2 hit_uv = start_uv + uv_delta * behind;
            float hit_depth = 1.0 / mix(start_inverse_depth, end_inverse_depth, behind);
            float separation = SSRDepthDelta(hit_uv, size, hit_depth);
            float thickness = max(0.04, hit_depth * 0.01);
            vec3 hit_normal = texelFetch(normalBuffer, ivec2(hit_uv * vec2(size)), 0).xyz;
            float facing = dot(hit_normal, -direction);
            if (separation >= 0.0 && separation < thickness && facing > 0.0)
            {
                vec2 edge = min(hit_uv, 1.0 - hit_uv);
                float confidence = smoothstep(0.0, 0.07, min(edge.x, edge.y));
                confidence *= 1.0 - smoothstep(thickness * 0.5, thickness, separation);
                confidence *= smoothstep(0.0, 0.2, facing);
                return vec4(hit_uv, 0.0, confidence);
            }
        }

        previous_t = t;
        previous_delta = delta;
    }

    return vec4(0.0);
}
