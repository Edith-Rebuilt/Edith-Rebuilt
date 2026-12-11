#ifdef GL_ES
precision mediump float;
#endif

varying vec4 Color0;
varying vec2 TexCoord0;
varying float Hue0;
varying float Strength0;
varying float Glow0;

uniform sampler2D Texture0;

// Tono (0 a 1) a RGB con saturación y brillo máximos
vec3 HueToRGB(float hue)
{
	vec3 k = mod(vec3(5.0, 3.0, 1.0) + hue * 6.0, 6.0);
	return 1.0 - clamp(min(k, 4.0 - k), 0.0, 1.0);
}

void main(void)
{
	vec4 texel = texture2D(Texture0, TexCoord0);
	if (texel.a <= 0.0)
		discard;

	// Se conserva el sombreado del sprite (luminancia) y se reemplaza el color
	float luminance = dot(texel.rgb, vec3(0.299, 0.587, 0.114));
	vec3 rainbow = HueToRGB(fract(Hue0));
	vec3 tinted = rainbow * (0.35 + 0.65 * luminance) + rainbow * Glow0;

	vec3 rgb = mix(texel.rgb, tinted, Strength0);
	gl_FragColor = vec4(rgb * Color0.rgb, texel.a * Color0.a);
}
