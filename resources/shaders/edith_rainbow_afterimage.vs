attribute vec3 Position;
attribute vec4 Color;
attribute vec2 TexCoord;
attribute float Hue;
attribute float Strength;
attribute float Glow;

varying vec4 Color0;
varying vec2 TexCoord0;
varying float Hue0;
varying float Strength0;
varying float Glow0;

uniform mat4 Transform;

void main(void)
{
	Color0 = Color;
	TexCoord0 = TexCoord;
	Hue0 = Hue;
	Strength0 = Strength;
	Glow0 = Glow;
	gl_Position = Transform * vec4(Position.xyz, 1.0);
}
