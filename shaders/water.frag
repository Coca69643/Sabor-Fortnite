#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float uTime;
uniform vec3 uCamera;
uniform float uYaw;
uniform float uPitch;
uniform float uFocal;
out vec4 fragColor;
void main() {
  vec2 pixel=FlutterFragCoord().xy-uSize*.5;
  vec3 ray=normalize(vec3(pixel.x/(uSize.y*uFocal),-pixel.y/(uSize.y*uFocal),1));
  ray=vec3(ray.x,ray.y*cos(uPitch)+ray.z*sin(uPitch),-ray.y*sin(uPitch)+ray.z*cos(uPitch));
  ray=vec3(ray.x*cos(uYaw)+ray.z*sin(uYaw),ray.y,-ray.x*sin(uYaw)+ray.z*cos(uYaw));
  float t=(.4-uCamera.y)/min(-.001,ray.y);
  vec2 p=(uCamera+ray*t).xz;
  float wave=sin(p.x*2.2+uTime*1.4)*sin(p.y*1.7-uTime*.8);
  vec3 normal=normalize(vec3(-.15*cos(p.x*2.2+uTime*1.4),1,-.12*sin(p.y*1.7-uTime*.8)));
  float sun=pow(max(0.0,dot(reflect(ray,normal),normalize(vec3(-.4,.8,-.3)))),28.0);
  float fresnel=pow(1.0-max(0.0,dot(-ray,normal)),3.0);
  vec3 color=mix(vec3(.22,.49,.51),vec3(.64,.81,.79),fresnel*.7+wave*.07+.16);
  color+=sun*vec3(.48,.43,.3);
  fragColor=vec4(color*.86,.86);
}
