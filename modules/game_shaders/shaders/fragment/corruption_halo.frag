// The halo of a corrupted item (OTSERV data/corruption/), worn by the item
// widget through ItemsDatabase.setCorruptionGlow (gamelib/items.lua).
//
// Two stepped rings round the sprite's outline: a strong one on the pixels
// touching it and a faint one a pixel further out, breathing on the same beat
// as "Outline - Pulse". It needs useFramebuffer: a plain item draw is cropped
// to the sprite's own bounding box, which would cut the rings off at every
// outer edge, while the framebuffer gives the item a 64x64 canvas with room
// round it. OFFSET is one pixel of that canvas, as outline.frag has it.
//
// Approved as option B of the browser preview of 2026-12-03 (blood red
// #D42A20, faint ring at 38%).
uniform sampler2D u_Tex0;
uniform float u_Time;
varying vec2 v_TexCoord;

const float OFFSET = 1.0 / 64.0;
const vec3 GLOW = vec3(0.831, 0.165, 0.125);
const float FAINT = 0.38;

float solid(vec2 at)
{
    if (at.x < 0.0 || at.y < 0.0 || at.x > 1.0 || at.y > 1.0)
        return 0.0;
    return step(0.5, texture2D(u_Tex0, at).a);
}

void main()
{
    vec4 col = texture2D(u_Tex0, v_TexCoord);
    if (col.a >= 0.5) {
        gl_FragColor = col;
        return;
    }

    float near = 0.0;
    float far = 0.0;
    for (float dx = -2.0; dx < 2.5; dx += 1.0) {
        for (float dy = -2.0; dy < 2.5; dy += 1.0) {
            float s = solid(v_TexCoord + vec2(dx, dy) * OFFSET);
            if (abs(dx) < 1.5 && abs(dy) < 1.5)
                near = max(near, s);
            else
                far = max(far, s);
        }
    }

    float pulse = 0.675 + 0.325 * sin(u_Time * 5.0);
    float ring = near > 0.0 ? 1.0 : (far > 0.0 ? FAINT : 0.0);
    if (ring == 0.0) {
        gl_FragColor = col;
        return;
    }
    gl_FragColor = vec4(GLOW, ring * pulse);
}
