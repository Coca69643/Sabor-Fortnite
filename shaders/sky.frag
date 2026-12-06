#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float uTime;
uniform float uYaw;
uniform float uPitch;
out vec4 fragColor;
float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
float noise(vec2 p) {
  vec2 i=floor(p),f=fract(p); f=f*f*(3.0-2.0*f);
  return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void main() {
  vec2 uv=FlutterFragCoord().xy/uSize;
  float horizon=clamp(uv.y+uPitch*.6,0.0,1.0);
  vec3 sky=mix(vec3(.32,.61,.83),vec3(.96,.88,.68),pow(horizon,1.4));
  vec2 cloud=vec2(uv.x*uSize.x/uSize.y+uYaw*.6,uv.y+uPitch*.4)*4.0+vec2(uTime*.018,0);
  float n=noise(cloud)*.6+noise(cloud*2.0)*.27+noise(cloud*4.0)*.13;
  float coverage=smoothstep(.53,.76,n)*(1.0-smoothstep(.42,.85,uv.y));
  sky=mix(sky,vec3(.98,.97,.91),coverage*.75);
  vec2 sun=vec2(.75-uYaw*.2,.22+uPitch*.45);
  vec2 d=(uv-sun)*vec2(uSize.x/uSize.y,1);
  sky+=vec3(.15,.11,.04)*exp(-dot(d,d)*75.0);
  fragColor=vec4(sky,1);
}
