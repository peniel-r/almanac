// Colors as in AppDesign (materials.md), from its reference/appdesign.h. They are 0xAARRGGBB.
module almanac::look;
import std::math;

fn float linear(uint channel) @local
{
	float c = (float)(channel & 0xFF) / 255;
	return c <= 0.04045f ? c / 12.92f : math::pow((c + 0.055f) / 1.055f, 2.4f);
}

fn float luminance(uint color) => 0.2126f * linear(color >> 16) + 0.7152f * linear(color >> 8) + 0.0722f * linear(color);

fn float contrast(uint a, uint b) // Of WCAG: text needs 4.5, icons and edges 3
{
	float x = luminance(a) + 0.05f;
	float y = luminance(b) + 0.05f;
	return x > y ? x / y : y / x;
}

fn float hue_of(uint color) // 0 to 360
{
	float r = (float)(color >> 16 & 0xFF);
	float g = (float)(color >> 8 & 0xFF);
	float b = (float)(color & 0xFF);
	float most = math::max(r, g, b);
	float range = most - math::min(r, g, b);
	float hue = range == 0 ? 0 : most == r ? (g - b) / range : most == g ? 2 + (b - r) / range : 4 + (r - g) / range;
	return hue < 0 ? hue * 60 + 360 : hue * 60;
}

fn float saturation_of(uint color) // 0 to 1, as in HSL
{
	float r = (float)(color >> 16 & 0xFF) / 255;
	float g = (float)(color >> 8 & 0xFF) / 255;
	float b = (float)(color & 0xFF) / 255;
	float most = math::max(r, g, b);
	float least = math::min(r, g, b);
	float both = most + least;
	return most == least ? 0 : (most - least) / (both > 1 ? 2 - both : both);
}

fn uint from_hsl(float hue, float saturation, float lightness)
{
	float reach = saturation * math::min(lightness, 1 - lightness);
	uint result = 0xFF;
	for (int i = 0; i < 3; i++)
	{
		float k = ((i == 0 ? 0.0f : i == 1 ? 8.0f : 4.0f) + hue / 30) % 12.0f;
		float c = lightness - reach * math::max(-1.0f, math::min(k - 3, 9 - k, 1.0f));
		result = result << 8 | (uint)math::round(c * 255);
	}
	return result;
}

fn uint with_opacity(uint color, float opacity) => (color & 0xFFFFFF) | (uint)((float)(color >> 24) * opacity + 0.5f) << 24;

fn uint mix(uint below, uint above, float amount) // Opaque
{
	uint result = 0xFF;
	for (int shift = 16; shift >= 0; shift -= 8)
	{
		float a = (float)(below >> shift & 0xFF);
		float b = (float)(above >> shift & 0xFF);
		result = result << 8 | (uint)(a + (b - a) * amount + 0.5f);
	}
	return result;
}

struct Palette
{
	bool is_dark;
	bool is_contrast; // A contrast theme of Windows: only its colors, and no effects (W1)
	uint pastel;
	uint well;
	uint field;
	uint frost;       // Opaque; the header makes it translucent over the backdrop
	uint text;
	uint muted;
	uint hairline;
	uint accent;
	uint on_accent;
	uint negative;
	uint ink;         // Black or white, for the plates of glaze
}

fn bool Palette.is_same(&self, Palette* other)
{
	if (self.is_dark != other.is_dark || self.is_contrast != other.is_contrast) return false;
	uint[*] mine = { self.pastel, self.well, self.field, self.frost, self.text, self.muted, self.hairline, self.accent, self.on_accent, self.negative, self.ink };
	uint[*] its = { other.pastel, other.well, other.field, other.frost, other.text, other.muted, other.hairline, other.accent, other.on_accent, other.negative, other.ink };
	return mine == its;
}

const uint DARK_INK @local = 0xFF14171C;

fn uint readable_on(uint color)
{
	if (contrast(color, 0xFFFFFFFF) >= 4.5f) return 0xFFFFFFFF;
	return contrast(color, DARK_INK) >= 4.5f ? DARK_INK : 0xFF000000;
}

fn Palette palette_create(uint accent, bool is_dark)
{
	float hue = hue_of(accent);
	float tint = math::min(1.0f, saturation_of(accent) / 0.5f); // A gray accent gives gray surfaces
	float s = (is_dark ? 0.17f : 0.42f) * tint;
	Palette p = {
		.is_dark = is_dark,
		.pastel = from_hsl(hue, s, is_dark ? 0.12f : 0.97f),
		.well = from_hsl(hue, s, is_dark ? 0.09f : 0.94f),
		.field = from_hsl(hue, s, is_dark ? 0.07f : 0.91f),
		.frost = from_hsl(hue, is_dark ? 0.24f * tint : s, is_dark ? 0.143f : 0.965f),
		.text = is_dark ? 0xFFF2F4F8 : DARK_INK,
		.muted = from_hsl(hue, 0.10f * tint, is_dark ? 0.68f : 0.38f),
		.hairline = is_dark ? 0x26FFFFFF : 0x26000000,
		.accent = accent | 0xFF000000,
		.negative = is_dark ? 0xFFF1666A : 0xFFBD252F,
		.ink = is_dark ? 0xFFFFFFFF : 0xFF000000,
	};
	// An accent that could not be seen on the window becomes darker or lighter until it can (W4)
	for (int i = 0; i < 40 && contrast(p.accent, p.pastel) < 3; i++) p.accent = mix(p.accent, p.ink, 0.05f);
	p.on_accent = readable_on(p.accent);
	return p;
}

// The colors that a calendar can have, by the name in its file
enum Tint : (String name, float hue)
{
	BLUE   { "blue", 215 },
	GREEN  { "green", 150 },
	ORANGE { "orange", 28 },
	RED    { "red", 355 },
	PURPLE { "purple", 270 },
	TEAL   { "teal", 185 },
	PINK   { "pink", 325 },
	GRAY   { "gray", -1 },
}

fn Tint tint_named(String name)
{
	foreach (tint : Tint::values) if (tint.name == name) return tint;
	return BLUE;
}

fn uint accent_of(Tint tint) => tint == GRAY ? 0xFF70757A : from_hsl(tint.hue, 0.72f, 0.46f);

struct ThemeSpec
{
	String id;
	String title;
	bool is_dark;
	uint pastel;
	uint well;
	uint field;
	uint frost;
	uint text;
	uint muted;
	uint accent;
	uint negative;
}

const ThemeSpec[*] THEMES = {
	// Nord (https://www.nordtheme.com, MIT)
	{ "nord", "Nord", true, 0xFF2E3440, 0xFF3B4252, 0xFF252A34, 0xFF343B49, 0xFFECEFF4, 0xFFA5AEBF, 0xFF88C0D0, 0xFFBF616A },
	// Catppuccin (https://catppuccin.com, MIT)
	{ "catppuccin-latte", "Latte", false, 0xFFEFF1F5, 0xFFE6E9EF, 0xFFDCE0E8, 0xFFF5F7FA, 0xFF4C4F69, 0xFF5C5F77, 0xFF8839EF, 0xFFD20F39 },
	{ "catppuccin-frappe", "Frappé", true, 0xFF303446, 0xFF292C3C, 0xFF232634, 0xFF373B4E, 0xFFC6D0F5, 0xFFA5ADCE, 0xFFCA9EE6, 0xFFE78284 },
	{ "catppuccin-macchiato", "Macchiato", true, 0xFF24273A, 0xFF1E2030, 0xFF181926, 0xFF2C3046, 0xFFCAD3F5, 0xFFA5ADCB, 0xFFC6A0F6, 0xFFED8796 },
	{ "catppuccin-mocha", "Mocha", true, 0xFF1E1E2E, 0xFF181825, 0xFF11111B, 0xFF26263A, 0xFFCDD6F4, 0xFFA6ADC8, 0xFFCBA6F7, 0xFFF38BA8 },
	// Brim example themes
	{ "aurora", "Aurora", true, 0xFF0B1220, 0xFF131D30, 0xFF080E1A, 0xFF17243A, 0xFFE3F1F4, 0xFF8FA6B8, 0xFF5EEAD4, 0xFFFB7185 },
	{ "ember", "Ember", true, 0xFF1A1210, 0xFF261B17, 0xFF130D0B, 0xFF2E201B, 0xFFF7E9DF, 0xFFB09A8C, 0xFFFF8A4C, 0xFFFF5D5D },
	{ "grove", "Grove", true, 0xFF18211B, 0xFF222E26, 0xFF121914, 0xFF29362D, 0xFFE6EEDF, 0xFF97A892, 0xFFA3C585, 0xFFE58A7B },
	{ "parchment", "Parchment", false, 0xFFF4ECD8, 0xFFECE0C4, 0xFFE4D7B8, 0xFFF8F2E4, 0xFF3B2F22, 0xFF6B5A45, 0xFF8C4A1F, 0xFFA32A1E },
	{ "sakura", "Sakura", false, 0xFFFFF3F6, 0xFFFCE7ED, 0xFFF9DCE4, 0xFFFFF8FA, 0xFF4A2C37, 0xFF7B5463, 0xFFC2386B, 0xFFC4283C },
};

fn bool palette_named(String name, uint custom_accent, bool has_custom_accent, Palette* out)
{
	foreach (&t : THEMES)
	{
		if (t.id != name) continue;
		Palette p = {
			.is_dark = t.is_dark,
			.pastel = t.pastel,
			.well = t.well,
			.field = t.field,
			.frost = t.frost,
			.text = t.text,
			.muted = t.muted,
			.hairline = t.is_dark ? 0x26FFFFFF : 0x26000000,
			.accent = has_custom_accent ? (custom_accent | 0xFF000000) : t.accent,
			.negative = t.negative,
			.ink = t.is_dark ? 0xFFFFFFFF : 0xFF000000,
		};
		for (int i = 0; i < 40 && contrast(p.accent, p.pastel) < 3; i++) p.accent = mix(p.accent, p.ink, 0.05f);
		for (int i = 0; i < 40 && contrast(p.muted, p.pastel) < 4.5f; i++) p.muted = mix(p.muted, p.text, 0.05f);
		p.on_accent = readable_on(p.accent);
		*out = p;
		return true;
	}
	return false;
}

fn uint text_preset_color(String name, Palette* p)
{
	switch (name)
	{
		case "white": return 0xFFFFFFFF;
		case "snow": return 0xFFE8EEF5;
		case "cream": return 0xFFF6EEDC;
		case "slate": return 0xFF334155;
		case "charcoal": return 0xFF1E242B;
		case "black": return 0xFF0D1117;
		case "accent": return p.accent;
		case "mint": return p.is_dark ? 0xFFA7F3D0 : 0xFF065F46;
		case "amber": return p.is_dark ? 0xFFFDE68A : 0xFF78350F;
		default: return 0;
	}
}

fn void apply_text_color(Palette* p, String name)
{
	if (p.is_contrast || name.len == 0) return;
	uint color = text_preset_color(name, p);
	if (color == 0) return;
	for (int i = 0; i < 60 && contrast(color, p.pastel) < 4.5f; i++) color = mix(color, p.ink, 0.08f);
	if (contrast(color, p.pastel) < 4.5f) color = p.ink;
	p.text = color;
	uint muted = mix(color, p.pastel, 0.25f);
	for (int i = 0; i < 60 && contrast(muted, p.pastel) < 4.5f; i++) muted = mix(muted, p.ink, 0.08f);
	if (contrast(muted, p.pastel) < 4.5f) muted = color;
	p.muted = muted;
}

struct Shades // Of an event
{
	uint plate; // Behind its text
	uint edge;  // The stripe at its side, at least 3:1 on the pastel
	uint text;  // At least 4.5:1 on the plate
}

fn Shades shades_of(Tint tint, Palette* p)
{
	if (p.is_contrast) return { p.pastel, p.text, p.text };
	float s = tint == GRAY ? 0 : 0.70f;
	Shades shades = { .edge = from_hsl(tint.hue < 0 ? 0 : tint.hue, s, p.is_dark ? 0.62f : 0.45f), .text = p.text };
	for (int i = 0; i < 40 && contrast(shades.edge, p.pastel) < 3; i++) shades.edge = mix(shades.edge, p.ink, 0.05f);
	shades.plate = mix(p.pastel, shades.edge, p.is_dark ? 0.24f : 0.16f);
	return shades;
}
