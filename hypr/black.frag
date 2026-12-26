#version 300 es
// All black: what screen_sleep.lua shows on a monitor that can't be put in
// standby. On an OLED a black pixel is an unlit one.
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
layout(location = 0) out vec4 fragColor;
void main() {
    fragColor = vec4(texture(tex, v_texcoord).rgb * 0.0, 1.0);
}
