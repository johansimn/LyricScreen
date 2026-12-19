#version 320 es

// Japan Map's buildings, as the Mac's DistrictRelief Metal shader draws them: `mvp` carries the
// camera's orthographic projection and the Mac's depth (0.5 - distance toward the viewer / 26000).
uniform FrameInfo {
  mat4 mvp;
}
frame_info;

in vec3 position;
in vec4 color;
out vec4 v_color;

void main() {
  v_color = color;
  gl_Position = frame_info.mvp * vec4(position, 1.0);
}
