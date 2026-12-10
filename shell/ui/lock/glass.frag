#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Uniforms {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 sceneRect;
    vec2 maskStep;
    vec2 sceneStep;
    vec4 accent;
    float accentTint;
    float refractionStrength;
    float glassThickness;
    float highlightStrength;
    float rimWidth;
    float tintAlpha;
    float saturationBoost;
    float brightnessBoost;
    float shadowStrength;
    float innerShade;
    float backdropDim;
} ubuf;

layout(binding = 1) uniform sampler2D mask;
layout(binding = 2) uniform sampler2D backgroundImage;

float coverage(vec2 uv) {
    return texture(mask, uv).a;
}

// A small binomial Gaussian. Its first moment gives the height gradient from
// the same mask samples, so the slope follows the rounded field at the rim.
float tapWeight(int x) {
    return x == 0 ? 6.0 : abs(float(x)) == 1.0 ? 4.0 : 1.0;
}

vec2 heightGradient(vec2 uv, float radius) {
    vec2 stepSize = ubuf.maskStep * (radius * 0.44);
    vec2 gradient = vec2(0.0);
    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            vec2 tap = vec2(float(x), float(y));
            float height = coverage(uv + tap * stepSize);
            gradient += tap * height * tapWeight(x) * tapWeight(y);
        }
    }
    return gradient / 256.0;
}

float softShadow(vec2 uv) {
    // Rotate the shadow kernel so straight glyph strokes do not show rows of taps.
    mat2 rotation = mat2(0.93, 0.37, -0.37, 0.93);
    vec2 origin = uv - vec2(0.0, 6.0) * ubuf.maskStep;
    float sum = 0.0;
    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            vec2 tap = rotation * vec2(float(x), float(y));
            sum += coverage(origin + tap * ubuf.maskStep * 3.5) * tapWeight(x) * tapWeight(y);
        }
    }
    return sum * (ubuf.shadowStrength / 256.0);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float alpha = coverage(uv);
    float shadow = alpha >= 0.999 ? 0.0 : softShadow(uv);
    if (alpha < 0.001) {
        fragColor = vec4(0.0, 0.0, 0.0, shadow) * ubuf.qt_Opacity;
        return;
    }

    // The height field rolls into the glyph over a wide band. Interior samples stay put.
    vec2 gradient = heightGradient(uv, ubuf.glassThickness);
    vec3 normal = normalize(vec3(gradient * 3.3, 1.0));
    float edge = length(normal.xy);
    vec2 inward = normal.xy * ubuf.sceneStep;
    vec2 sceneUV = ubuf.sceneRect.xy + uv * ubuf.sceneRect.zw + inward * ubuf.refractionStrength;
    vec2 fringe = inward * 1.15;
    vec3 glass = vec3(texture(backgroundImage, sceneUV + fringe).r,
                      texture(backgroundImage, sceneUV).g,
                      texture(backgroundImage, sceneUV - fringe).b);
    float luma = dot(glass, vec3(0.2126, 0.7152, 0.0722));
    glass = mix(vec3(luma), glass, 1.0 + ubuf.saturationBoost);
    glass *= (1.0 - ubuf.backdropDim) * (1.0 + ubuf.brightnessBoost);
    glass = mix(glass, ubuf.accent.rgb, ubuf.accentTint);
    glass = mix(clamp(glass, 0.0, 1.0), vec3(1.0), ubuf.tintAlpha);

    vec2 lightAxis = vec2(0.57, 0.82);
    float facing = dot(normal.xy, lightAxis);
    float specular = pow(max(0.0, dot(normal, vec3(lightAxis * 0.82, 0.572))), 8.0);
    float transmitted = pow(max(0.0, -facing), 1.7);
    glass *= 1.0 - transmitted * ubuf.innerShade;
    glass = mix(glass, vec3(1.0), edge * (specular * 0.58 + transmitted * 0.25) * ubuf.highlightStrength);

    // Probe toward the outside of the contour for a narrow, antialiased rim.
    vec2 rimOffset = gradient / max(length(gradient), 0.001) * ubuf.maskStep * ubuf.rimWidth;
    float rim = max(0.0, alpha - coverage(uv - rimOffset));
    float rimLight = mix(0.14, 0.80, smoothstep(-0.75, 0.75, facing));
    glass = mix(glass, vec3(1.0), rim * rimLight * ubuf.highlightStrength);

    // The interior is a refracted copy of the actual wallpaper. Alpha covers the
    // contour and composites the separate, soft shadow around it.
    float glassAlpha = alpha * 0.96;
    fragColor = vec4(glass * glassAlpha, glassAlpha + shadow * (1.0 - alpha)) * ubuf.qt_Opacity;
}
