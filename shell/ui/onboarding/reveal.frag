#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 viewport;
    vec2 center;
    vec2 halfSize;
    float radius;
    float topRadius;
    float travelProgress;
    float extent;
    float echoDelay;
    float ringWidth;
    float feather;
    float glow;
    float echoStrength;
    vec4 accent;
};

float ease(float inputProgress) {
    float t = clamp(inputProgress, 0.0, 1.0);
    float tail = 1.0 - t;
    return t < 0.5 ? 4.0 * t * t * t : 1.0 - 4.0 * tail * tail * tail;
}

void main() {
    float front = extent * ease(travelProgress / (1.0 - echoDelay));
    float echoFront = extent * ease((travelProgress - echoDelay) / (1.0 - echoDelay));
    vec2 p = qt_TexCoord0 * viewport - center;
    float r = p.y < 0.0 ? topRadius : radius;
    vec2 q = abs(p) - halfSize + r;
    float sdf = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float edge = sdf - front;

    // At the handoff the opening is exactly the pill's silhouette.
    float opening = mix(0.8, feather, smoothstep(0.0, feather, front));
    float black = smoothstep(0.0, opening, edge);
    float ring = 1.0 - smoothstep(ringWidth * 0.5, ringWidth * 0.5 + 1.0, abs(edge));
    ring = max(ring, 0.34 * (1.0 - smoothstep(0.0, glow, abs(edge))));
    ring *= smoothstep(0.0, glow, front);
    float echo = (1.0 - smoothstep(0.0, glow, abs(sdf - echoFront))) * echoStrength
        * smoothstep(0.0, glow, echoFront);
    float lit = max(ring, echo);
    fragColor = vec4(accent.rgb * lit, lit + black * (1.0 - lit)) * qt_Opacity;
}
