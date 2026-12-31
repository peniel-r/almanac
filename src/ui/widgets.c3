// The controls: glaze for what can be clicked (M5), wells for input (M3), and icons of 1 px lines (I2).
module almanac::app;
import almanac::edit, almanac::form, almanac::look, almanac::render, almanac::ui, almanac::win, std::math;

fn float hair() => math::max(1.0f, math::round(render::scale())) / render::scale(); // At least one physical pixel (W6)

fn void tick(Spring* spring, float pixels) // One frame
{
	if (spring.value == spring.target && spring.velocity == 0) return;
	spring.step(app.dt);
	if (spring.is_done(pixels))
	{
		spring.set(spring.target);
	}
	else
	{
		app.is_moving = true;
	}
}

// Every part that is on the screen comes through here. Its box is relative to the surface that is being drawn
fn ulong add_part(Part part, String name)
{
	if (part.id == 0) part.id = ui::id_of(part.action, part.value, part.key);
	if (app.is_picture) return 0;
	part.box = part.box.moved(app.offset_x, app.offset_y);
	part.visible = ui::intersect(part.box, app.clip);
	part.scroll = app.scroll_now;
	app.parts.add(part, name);
	return part.id;
}

fn void label(String text, Box box) => render::text(text, box, app.look.palette.muted);

fn float heading(String text, float y) // Of a group in a popup. Returns where it ends
{
	render::text(text, { 14, y, 300, 20 }, app.look.palette.muted, { .size = 12, .is_strong = true });
	return y + 22;
}

fn float wrapped(String text, Box box, uint color, Style style = {})
{
	style.wraps = true;
	Point size = render::text_size(text, style, box.width);
	render::text(text, { box.x, box.y, box.width, math::min(size.y, box.height) }, color, style);
	return math::ceil(math::min(size.y, box.height));
}

fn void shadow(Box box, float radius, float blur, float down, float opacity)
{
	if (app.look.palette.is_contrast) return;
	const int STEPS = 6;
	for (int i = 0; i < STEPS; i++)
	{
		float out = blur / 2 * (1 - 2 * (float)i / STEPS);
		render::fill(box.moved(0, down).inset(-out, -out), look::with_opacity(0xFF000000, opacity / STEPS), radius + math::max(out, 0.0f));
	}
}

// ---- Glaze

enum Plate { BUTTON, ROW, CHOICE, TOOL, MAIN }

fn Light light_of(ulong id)
{
	if (id != 0) foreach (light : app.lights) if (light.id == id) return light;
	return {};
}

fn void step_lights()
{
	foreach (id : (ulong[]) { app.hovered, app.pressed })
	{
		if (id == 0 || light_of(id).id == id) continue;
		foreach (&light : app.lights)
		{
			if (light.id != 0) continue;
			light.id = id;
			break;
		}
	}
	foreach (&light : app.lights)
	{
		if (light.id == 0) continue;
		bool is_pressed = light.id == app.pressed && app.drag.kind <= WAITING;
		fade(&light.hover, light.id == app.hovered, 0.120f);
		fade(&light.press, is_pressed, is_pressed ? 0.060f : 0.200f);
		if (light.hover == 0 && light.press == 0 && light.id != app.hovered && !is_pressed) light.id = 0;
	}
}

fn void fade(float* value, bool is_on, float seconds) // Linear (V1)
{
	float to = is_on ? 1 : 0;
	if (*value == to) return;
	float step = app.look.is_animated ? app.dt / seconds : 1;
	*value = is_on ? math::min(1.0f, *value + step) : math::max(0.0f, *value - step);
	if (*value != to) app.is_moving = true;
}

fn void plate(ulong id, Box box, float radius, Plate kind, bool is_on)
{
	Palette* p = &app.look.palette;
	Light light = light_of(id);
	bool is_filled = kind == MAIN || (is_on && kind != TOOL);
	if (p.is_contrast) // Frames and the colors of Windows instead of shades
	{
		if (is_filled || is_on) render::fill(box, p.accent, radius);
		if (light.hover > 0 || light.press > 0)
		{
			render::outline(box, is_filled || is_on ? p.text : p.accent, radius, 2);
		}
		else if (kind != ROW && kind != TOOL)
		{
			render::outline(box, p.text, radius, hair());
		}
		return;
	}
	if (light.press > 0 && box.width < 200) box = box.inset(box.width * 0.005f * light.press, box.height * 0.005f * light.press);
	if (is_filled)
	{
		render::fill(box, p.accent, radius);
		// Away from the color of its text, so that stays readable
		uint shade = look::luminance(p.on_accent) > 0.5f ? 0xFF000000 : 0xFFFFFFFF;
		render::fill(box, look::with_opacity(shade, 0.10f * light.hover + 0.08f * light.press), radius);
		render::outline(box, 0x1FFFFFFF, radius, hair());
		return;
	}
	float dark = p.is_dark ? 1 : 0;
	if (kind == BUTTON || kind == CHOICE)
	{
		render::fill(box, look::with_opacity(p.ink, 0.035f + 0.035f * dark), radius);
		render::outline(box, look::with_opacity(p.ink, 0.085f + 0.035f * dark), radius, hair());
	}
	if (is_on)
	{
		render::fill(box, look::with_opacity(p.accent, 0.14f), radius);
		render::outline(box, look::with_opacity(p.accent, 0.28f), radius, hair());
	}
	bool is_choice = kind == CHOICE;
	uint color = is_choice ? p.accent : p.ink;
	render::fill(box, look::with_opacity(color, (is_choice ? 0.14f : 0.075f + 0.025f * dark) * light.hover), radius);
	render::outline(box, look::with_opacity(color, (is_choice ? 0.56f : 0.28f + 0.06f * dark) * light.hover), radius, hair());
	render::fill(box, look::with_opacity(p.ink, (0.055f + 0.005f * dark) * light.press), radius);
}

fn void button(Action action, Box box, String text, Plate kind, long value = 0, String name = "")
{
	ulong id = add_part({ .action = action, .value = value, .role = BUTTON, .box = box, .takes_focus = true }, name.len > 0 ? name : text);
	plate(id, box, 6, kind, false);
	render::text(text, box, kind == MAIN ? app.look.palette.on_accent : app.look.palette.text, { .is_centered = true });
}

fn void tool(Action action, Box box, Icon icon, String name)
{
	ulong id = add_part({ .action = action, .role = BUTTON, .box = box, .takes_focus = true, .has_tip = true }, name);
	bool is_on = id != 0 && ((app.popup.surface.is_open && app.popup.origin == id) || (action == SETTINGS && app.in_settings));
	plate(id, box, 6, TOOL, is_on);
	draw_icon(icon, box, app.look.palette.text);
}

// One of several. Moves x on, and y if the line is full
fn float chip(float* x, float y, float width, Part part, String text)
{
	float wide = math::ceil(render::text_size(text).x) + 20;
	wide = math::min(wide, width - 12);
	if (*x + wide > width - 6 && *x > 6)
	{
		*x = 6;
		y += 30;
	}
	Box box = { *x, y, wide, 28 };
	part.role = RADIO;
	part.box = box;
	part.takes_focus = true;
	ulong id = add_part(part, text);
	plate(id, box, 6, CHOICE, part.is_on);
	render::text(text, { box.x + 9, box.y, box.width - 18, box.height }, part.is_on ? app.look.palette.on_accent : app.look.palette.text, { .is_centered = true });
	*x += wide + 4;
	return y;
}

fn void draw_box(Box box, bool is_on, uint color, ulong id) // The square of a check box
{
	Palette* p = &app.look.palette;
	Light light = light_of(id);
	if (is_on)
	{
		render::fill(box, color, 4);
		draw_icon(CHECK, box, p.is_contrast ? p.on_accent : look::readable_on(color));
	}
	else
	{
		render::fill(box, p.field, 4);
		// Its edge alone shows that it is there, so it has 3:1
		render::outline(box, p.muted, 4, hair());
	}
	if (light.hover > 0) render::outline(box, look::with_opacity(p.is_contrast ? p.accent : p.ink, 0.5f * light.hover), 4, 2);
}

fn void draw_check(Action action, String key, Box box, String text, bool is_on, uint color)
{
	ulong id = add_part({ .action = action, .key = key, .role = CHECK, .box = box, .is_on = is_on, .takes_focus = true }, text);
	plate(id, box, 6, ROW, false);
	draw_box({ box.x + 6, box.y + (box.height - 18) / 2, 18, 18 }, is_on, color, 0);
	render::text(text, { box.x + 32, box.y, box.width - 36, box.height }, app.look.palette.text);
}

fn void message(Box box, String text, uint color) // Never by color alone: it has an icon and words
{
	Palette* p = &app.look.palette;
	if (!p.is_contrast) render::fill(box, look::mix(p.pastel, color, 0.12f), 6);
	render::outline(box, p.is_contrast ? p.text : look::with_opacity(color, 0.30f), 6, hair());
	draw_icon(WARNING, { box.x + 4, box.y, 24, box.height }, color);
	render::text(text, { box.x + 30, box.y, box.width - 34, box.height }, p.text);
}

fn void draw_focus()
{
	Part* part = app.shows_focus ? app.parts.find(app.focus) : null;
	if (!part || part.action == FIELD || part.visible.width <= 0) return;
	Palette* p = &app.look.palette;
	Box box = part.visible;
	if (part.role == ITEM && !p.is_contrast) render::fill(box, look::with_opacity(p.accent, p.is_dark ? 0.12f : 0.08f), 6);
	// Two rings, so that one of them stands out on any color
	render::outline(box.inset(-3, -3), p.pastel, 8, 1);
	render::outline(box.inset(-2, -2), p.is_contrast ? p.text : p.accent, 7, 2);
}

// ---- Fields

fn void draw_field(Field field, Box box, String name)
{
	Palette* p = &app.look.palette;
	Edit* edit = &app.fields[field.ordinal];
	ulong id = add_part({ .action = FIELD, .value = field.ordinal, .role = FIELD, .box = box, .takes_focus = true }, name);
	bool has_focus = id != 0 && id == app.focus;
	render::fill(box, p.field, 6);
	render::outline(box, has_focus ? p.accent : p.hairline, 6, has_focus ? 2 : hair());

	Style style = { .wraps = edit.has_lines };
	Box inner = edit.has_lines ? box.inset(9, 7) : box.inset(9, 2);
	float* scroll = &app.field_scroll[field.ordinal];
	String text = edit.str();
	if (!app.is_picture) app.field_boxes[field.ordinal] = inner.moved(app.offset_x, app.offset_y);
	if (text.len == 0) render::text(name, inner, p.muted, { .wraps = edit.has_lines });

	float width = edit.has_lines ? inner.width : 100000;
	Caret caret = render::caret_at(text, style, width, edit::units_before(text, edit.caret));
	float at = edit.has_lines ? caret.y : caret.x;
	float size = edit.has_lines ? inner.height : inner.width - 2;
	float extent = edit.has_lines ? caret.height : 1;
	if (!has_focus && !edit.has_lines) *scroll = 0;
	if (has_focus)
	{
		*scroll = math::min(*scroll, at);
		if (at + extent - *scroll > size) *scroll = at + extent - size;
	}
	render::clip(inner);
	float line = edit.has_lines ? 0 : math::round((inner.height - caret.height) / 2);
	Box place = edit.has_lines ? { inner.x, inner.y - *scroll, inner.width, 10000 } : { inner.x - *scroll, inner.y + line, width, caret.height };
	if (has_focus)
	{
		render::selection(text, style, place, edit::units_before(text, edit.from()), edit::units_before(text, edit.to()),
			p.is_contrast ? p.accent : look::with_opacity(p.accent, 0.35f));
	}
	render::text(text, place, p.text, style);
	if (has_focus) // It does not blink: that would need a timer (W5)
	{
		Box line_box = { render::snap(place.x + caret.x), place.y + caret.y, math::max(1.0f, hair()), caret.height };
		render::fill(line_box, p.text);
		app.caret = line_box.moved(app.offset_x, app.offset_y);
	}
	render::unclip();
}

// ---- Icons, in the middle of a box: 12 px of drawing for 16

enum Icon { BACK, FORWARD, PLUS, CHECK, DOTS, SLIDERS, WARNING, REPEAT }

fn float crisp(float value) // The middle of a physical pixel
{
	return (math::floor(value * render::scale()) + 0.5f) / render::scale();
}

fn void draw_icon(Icon icon, Box box, uint color)
{
	Palette* p = &app.look.palette;
	float x = crisp(box.x + box.width / 2);
	float y = crisp(box.y + box.height / 2);
	float w = hair();
	switch (icon)
	{
		case BACK:
		case FORWARD:
			float side = icon == BACK ? 1 : -1;
			render::line(x + 2 * side, y - 5, x - 3 * side, y, color, w);
			render::line(x - 3 * side, y, x + 2 * side, y + 5, color, w);
		case PLUS: // An action has the accent color (I3), if that can be seen
			uint action = p.is_contrast ? color : p.accent;
			render::line(x - 6, y, x + 6, y, action, w);
			render::line(x, y - 6, x, y + 6, action, w);
		case CHECK:
			render::line(x - 4, y, x - 1, y + 3, color, w * 1.5f);
			render::line(x - 1, y + 3, x + 4, y - 3, color, w * 1.5f);
		case DOTS:
			for (int i = -1; i <= 1; i++) render::fill({ x + (float)i * 5 - 1.25f, y - 1.25f, 2.5f, 2.5f }, color, 1.25f);
		case SLIDERS:
			for (int i = -1; i <= 1; i++)
			{
				float row = crisp(y + (float)i * 5);
				float knob = x + (i == 0 ? 3 : -3);
				render::line(x - 6, row, knob - 2, row, color, w);
				render::line(knob + 2, row, x + 6, row, color, w);
				render::outline({ knob - 2, row - 2, 4, 4 }, color, 2, w);
			}
		case WARNING:
			render::line(x, y - 6, x + 6, y + 5, color, w);
			render::line(x + 6, y + 5, x - 6, y + 5, color, w);
			render::line(x - 6, y + 5, x, y - 6, color, w);
			render::line(x, y - 2, x, y + 1, color, w);
			render::line(x, y + 3, x, y + 3.2f, color, w);
		case REPEAT:
			render::line(x - 4, y - 2, x + 4, y - 2, color, w);
			render::line(x + 4, y - 2, x + 2, y - 4, color, w);
			render::line(x + 4, y + 2, x - 4, y + 2, color, w);
			render::line(x - 4, y + 2, x - 2, y + 4, color, w);
	}
}
