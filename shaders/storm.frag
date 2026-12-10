#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float uTime;
uniform vec3 uCamera;
uniform float uYaw;
uniform float uPitch;
uniform float uFocal;
uniform float uRadius;
out vec4 fragColor;
void main() {
  vec2 q=(FlutterFragCoord().xy-uSize*.5)/(uSize.y*uFocal);
  vec3 r=normalize(vec3(q.x,-q.y,1));
  r=vec3(r.x,r.y*cos(uPitch)+r.z*sin(uPitch),-r.y*sin(uPitch)+r.z*cos(uPitch));
  r=vec3(r.x*cos(uYaw)+r.z*sin(uYaw),r.y,-r.x*sin(uYaw)+r.z*cos(uYaw));
  float a=dot(r.xz,r.xz),b=dot(uCamera.xz,r.xz);
  float disc=max(0.0,b*b-a*(dot(uCamera.xz,uCamera.xz)-uRadius*uRadius));
  float t=(-b+sqrt(disc))/max(.001,a);
  vec3 p=uCamera+r*t;
  float bands=pow(.5+.5*sin(p.y*2.5+atan(p.x,p.z)*uRadius*.6-uTime*2.0),12.0);
  float cells=pow(.5+.5*sin(p.x*1.8+p.z*1.1+sin(p.y*1.4+uTime)),18.0);
  float pulse=.5+.5*sin(uTime*1.5);
  float alpha=.12+bands*.2+cells*.15;
  vec3 color=mix(vec3(.28,.49,.58),vec3(.7,.84,.85),bands*.6+cells*.25+pulse*.1);
  fragColor=vec4(color*alpha,alpha);
}
