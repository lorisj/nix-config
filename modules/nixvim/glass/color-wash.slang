#language slang 2026
import kitty_custom_shader_types;

// Match only the dedicated, opaque statusline material. Rounded translucent
// pane backgrounds use a separate Kitty graphics layer beneath the text.
static const uint MASK_COLOR = 0x1b1c25;
static const uint ACCENT_PURPLE = 0xb888e2;
static const uint ACCENT_TEAL = 0x4bb1a7;
static const bool CLOCK_ONLY = false;

float3 linear_color(uint hex) {
    float3 srgb = float3(float((hex >> 16) & 255u), float((hex >> 8) & 255u), float(hex & 255u)) / 255.0f;
    return float3(
        srgb.x <= 0.04045f ? srgb.x / 12.92f : pow((srgb.x + 0.055f) / 1.055f, 2.4f),
        srgb.y <= 0.04045f ? srgb.y / 12.92f : pow((srgb.y + 0.055f) / 1.055f, 2.4f),
        srgb.z <= 0.04045f ? srgb.z / 12.92f : pow((srgb.z + 0.055f) / 1.055f, 2.4f)
    );
}

public float4 fragment_main(float4 color, KittyTextures t, KittyCustomShaderData d) {
    if (CLOCK_ONLY) return color;
    float3 base = linear_color(MASK_COLOR);
    // A tight linear-RGB tolerance excludes text, selections, and wallpaper.
    float delta = max(max(abs(color.r - base.r), abs(color.g - base.g)), abs(color.b - base.b));
    if (delta > 0.00015f || color.a < 0.999f) return color;
    float phase = d.wrapped_time(240u) * (6.28318530718f / 240.0f);
    float x = t.pos.x;
    float purple_field = exp(-pow((x - (0.39f + 0.10f * sin(phase))) * 4.8f, 2.0f));
    float teal_field = exp(-pow((x - (0.66f + 0.09f * cos(phase))) * 5.4f, 2.0f));
    float3 washed = lerp(base, linear_color(ACCENT_PURPLE), purple_field * 0.14f);
    washed = lerp(washed, linear_color(ACCENT_TEAL), teal_field * 0.13f);
    return float4(washed, color.a);
}
