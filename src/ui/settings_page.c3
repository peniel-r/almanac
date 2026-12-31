// Full-window Settings page on the pastel surface (M2) with grouped well cards (M3) and glaze controls (M5).
module almanac::app;
import almanac::data, almanac::form, almanac::look, almanac::render, almanac::ui, std::math;

fn void draw_settings_page()
{
	Palette* p = &app.look.palette;
	Box area = { 0, HEADER, app.width, math::max(1.0f, app.height - HEADER) };
	render::clip(area);
	float scroll = math::clamp(app.settings_scroll.value, 0.0f, math::max(0.0f, app.settings_most));
	float top = area.y - render::snap(scroll);
	if (!app.is_picture)
	{
		app.clip = area;
		app.scroll_now = &app.settings_scroll;
	}

	float margin = 20;
	float width = math::min(620.0f, math::max(280.0f, area.width - 2 * margin));
	float left = render::snap((area.width - width) / 2);
	float y = top + 20;

	// Page header: Back + Title
	Box back_box = { left, y, 88, 32 };
	ulong back_id = add_part({ .action = CLOSE_SETTINGS, .role = BUTTON, .box = back_box, .takes_focus = true }, "Back to calendar");
	plate(back_id, back_box, 6, BUTTON, false);
	draw_icon(BACK, { back_box.x + 4, back_box.y, 24, back_box.height }, p.text);
	render::text("Back", { back_box.x + 28, back_box.y, back_box.width - 32, back_box.height }, p.text);
	render::text("Settings", { left + 100, y, width - 100, 32 }, p.text, { .size = 20, .is_strong = true });
	add_part({ .role = TEXT, .box = { left + 100, y, width - 100, 32 }, .id = 4 }, "Settings");
	y += 48;

	// 1. Files & Import
	y = draw_settings_files(left, y, width);
	y += 14;

	// 2. Startup & Reminders
	y = draw_settings_startup(left, y, width);
	y += 14;

	// 3. Sync & This PC
	y = draw_settings_sync(left, y, width);
	y += 14;

	// 4. View & Calendars
	y = draw_settings_view(left, y, width);
	y += 14;

	// 5. Appearance (from Windows)
	y = draw_settings_appearance(left, y, width);
	y += 28;

	float content_height = y - top;
	if (!app.is_picture)
	{
		app.settings_most = math::max(0.0f, content_height - area.height);
		if (app.settings_scroll.target > app.settings_most) app.settings_scroll.set(app.settings_most);
	}
	draw_scroll_bar(area, scroll, app.settings_most);
	render::unclip();
	if (!app.is_picture)
	{
		app.clip = { 0, 0, app.width, app.height };
		app.scroll_now = null;
	}
}

fn float settings_card(Box box)
{
	Palette* p = &app.look.palette;
	bool translucent = app.look.is_translucent && app.look.backdrop != NONE && !p.is_contrast && app.look.transparency > 0;
	float alpha = math::clamp((float)(100 - app.look.transparency) / 100.0f + 0.08f, 0.08f, 1.0f);
	uint fill = translucent ? look::with_opacity(p.well, alpha) : p.well;
	render::fill(box, fill, 8);
	render::outline(box, p.hairline, 8, hair());
	return box.bottom();
}

fn float settings_section_title(String title, float x, float y, float width)
{
	render::text(title, { x, y, width, 22 }, app.look.palette.muted, { .size = 12, .is_strong = true });
	return y + 26;
}

fn float draw_settings_files(float left, float y, float width)
{
	Palette* p = &app.look.palette;
	float inner_x = left + 16;
	float inner_w = width - 32;
	Point path_sz = render::text_size(app.settings.folder, { .wraps = true }, inner_w);
	float note_h = app.import_note.len > 0 ? math::ceil(render::text_size(app.import_note, { .wraps = true }, inner_w).y) + 10 : 0;
	bool wraps_buttons = inner_w < 396;
	float btn_h = wraps_buttons ? FIELD_HEIGHT * 2 + 8 : FIELD_HEIGHT;
	float card_h = 14 + 26 + math::ceil(path_sz.y) + 12 + btn_h + note_h + 16;
	settings_card({ left, y, width, card_h });

	float cy = settings_section_title("Files & import", inner_x, y + 14, inner_w);
	cy += wrapped(app.settings.folder, { inner_x, cy, inner_w, 80 }, p.text) + 12;
	button(OPEN_FOLDER, { inner_x, cy, 124, FIELD_HEIGHT }, "Open folder", BUTTON);
	button(CHOOSE_FOLDER, { inner_x + 132, cy, 132, FIELD_HEIGHT }, "Choose folder", BUTTON);
	if (wraps_buttons)
	{
		cy += FIELD_HEIGHT + 8;
		button(IMPORT_ICS, { inner_x, cy, 124, FIELD_HEIGHT }, "Import .ics", BUTTON);
	}
	else
	{
		button(IMPORT_ICS, { inner_x + 272, cy, 124, FIELD_HEIGHT }, "Import .ics", BUTTON);
	}
	cy += FIELD_HEIGHT;
	if (app.import_note.len > 0) wrapped(app.import_note, { inner_x, cy + 10, inner_w, 120 }, p.text);
	return y + card_h;
}

fn float draw_settings_startup(float left, float y, float width)
{
	Palette* p = &app.look.palette;
	float inner_x = left + 16;
	float inner_w = width - 32;
	String note = "Closing the window keeps Almanac in the notification area so reminders still appear. Right-click the tray icon to quit.";
	float note_h = math::ceil(render::text_size(note, { .wraps = true }, inner_w).y);
	float card_h = 14 + 26 + FIELD_HEIGHT + 8 + note_h + 16;
	settings_card({ left, y, width, card_h });

	float cy = settings_section_title("Startup & reminders", inner_x, y + 14, inner_w);
	draw_check(START_WITH_WINDOWS, "", { inner_x - 6, cy, inner_w + 12, FIELD_HEIGHT }, "Start with Windows", app.start_with_windows, p.accent);
	cy += FIELD_HEIGHT + 8;
	wrapped(note, { inner_x, cy, inner_w, 80 }, p.muted);
	return y + card_h;
}

fn float draw_settings_sync(float left, float y, float width)
{
	Palette* p = &app.look.palette;
	float inner_x = left + 16;
	float inner_w = width - 32;
	String note = "Entries are stored as plain text, one line each, so git can carry them to other PCs and to a phone. Changes on this PC are counted under the PC name above.";
	float note_h = math::ceil(render::text_size(note, { .wraps = true }, inner_w).y);
	float status_h = app.pc_note.len > 0 ? 22 : 0;
	float card_h = 14 + 26 + FIELD_HEIGHT + status_h + 10 + note_h + 16;
	settings_card({ left, y, width, card_h });

	float cy = settings_section_title("Sync & this PC", inner_x, y + 14, inner_w);
	label("PC name", { inner_x, cy, 72, FIELD_HEIGHT });
	float field_w = math::max(120.0f, math::min(220.0f, inner_w - 76 - 84));
	draw_field(PC_NAME, { inner_x + 76, cy, field_w, FIELD_HEIGHT }, "PC name");
	button(SAVE_PC, { inner_x + 76 + field_w + 8, cy, 76, FIELD_HEIGHT }, "Save", BUTTON);
	cy += FIELD_HEIGHT;
	if (app.pc_note.len > 0)
	{
		render::text(app.pc_note, { inner_x + 76, cy + 4, inner_w - 76, 18 }, app.pc_note == "Saved" ? p.muted : p.negative, { .size = 12 });
		cy += status_h;
	}
	cy += 10;
	wrapped(note, { inner_x, cy, inner_w, 90 }, p.muted);
	return y + card_h;
}

fn float draw_settings_view(float left, float y, float width)
{
	Palette* p = &app.look.palette;
	float inner_x = left + 16;
	float inner_w = width - 32;
	sz cal_count = app.is_open ? app.store.entries[Kind.CALENDAR.ordinal].len() : 0;
	float cal_h = cal_count > 0 ? 28 + (float)cal_count * 32 : 0;
	float hol_h = 28 + 2 * 32;
	float card_h = 14 + 26 + 22 + 28 + 12 + FIELD_HEIGHT + 12 + hol_h + (cal_h > 0 ? 12 + cal_h : 0) + 16;
	settings_card({ left, y, width, card_h });

	float cy = settings_section_title("View & calendars", inner_x, y + 14, inner_w);
	render::text("Startup view", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	float cx = inner_x;
	foreach (i, view : View::values)
	{
		float wide = math::ceil(render::text_size(view.title).x) + 24;
		Box b = { cx, cy, wide, 28 };
		bool is_on = app.view == view;
		ulong id = add_part({ .action = SET_DEFAULT_VIEW, .value = i, .role = RADIO, .box = b, .is_on = is_on, .takes_focus = true }, view.title);
		plate(id, b, 6, CHOICE, is_on);
		render::text(view.title, b, is_on ? p.on_accent : p.text, { .is_centered = true });
		cx += wide + 6;
	}
	cy += 28 + 12;
	draw_check(SHOW_DONE, "", { inner_x - 6, cy, inner_w + 12, FIELD_HEIGHT }, "Show finished to-dos", app.shows_done, p.accent);
	cy += FIELD_HEIGHT + 12;

	render::text("Holidays", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 28;
	Shades us_shades = look::shades_of(BLUE, p);
	Shades mx_shades = look::shades_of(GREEN, p);
	draw_check(TOGGLE_HOLIDAYS_US, "", { inner_x - 6, cy, inner_w + 12, 30 }, "US holidays", app.settings.holidays_us, p.is_contrast ? p.accent : us_shades.edge);
	cy += 32;
	draw_check(TOGGLE_HOLIDAYS_MX, "", { inner_x - 6, cy, inner_w + 12, 30 }, "Mexican holidays", app.settings.holidays_mx, p.is_contrast ? p.accent : mx_shades.edge);
	cy += 32;

	if (cal_count > 0)
	{
		cy += 12;
		render::text("Visible calendars", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
		cy += 28;
		foreach (&c : app.store.entries[Kind.CALENDAR.ordinal])
		{
			Shades s = look::shades_of(look::tint_named(c.color), p);
			draw_check(CALENDAR, c.id, { inner_x - 6, cy, inner_w + 12, 30 }, c.title, !app.settings.is_hidden(c.id), p.is_contrast ? p.accent : s.edge);
			cy += 32;
		}
	}
	return y + card_h;
}

fn float measure_chips(float inner_w, String[] labels)
{
	float x = 0;
	float rows = 1;
	foreach (text : labels)
	{
		float wide = math::ceil(render::text_size(text).x) + 24;
		if (x + wide > inner_w && x > 0)
		{
			x = 0;
			rows += 1;
		}
		x += wide + 6;
	}
	return rows * 28 + (rows - 1) * 6;
}

fn float settings_key_chips(Action action, float left_x, float y, float inner_w, String[] labels, String[] keys, String current)
{
	Palette* p = &app.look.palette;
	float cx = left_x;
	float cy = y;
	foreach (i, text : labels)
	{
		float wide = math::ceil(render::text_size(text).x) + 24;
		if (cx + wide > left_x + inner_w && cx > left_x)
		{
			cx = left_x;
			cy += 34;
		}
		Box b = { cx, cy, wide, 28 };
		bool is_on = current == keys[i];
		ulong id = add_part({ .action = action, .key = keys[i], .role = RADIO, .box = b, .is_on = is_on, .takes_focus = true }, text);
		plate(id, b, 6, CHOICE, is_on);
		render::text(text, b, is_on ? p.on_accent : p.text, { .is_centered = true });
		cx += wide + 6;
	}
	return cy + 28;
}

fn void settings_choices(Action action, float x, float y, String[] labels, String[] values, String current)
{
	Palette* p = &app.look.palette;
	float cx = x;
	foreach (i, text : labels)
	{
		float wide = math::ceil(render::text_size(text).x) + 24;
		Box b = { cx, y, wide, 28 };
		bool is_on = current == values[i];
		ulong id = add_part({ .action = action, .value = i, .role = RADIO, .box = b, .is_on = is_on, .takes_focus = true }, text);
		plate(id, b, 6, CHOICE, is_on);
		render::text(text, b, is_on ? p.on_accent : p.text, { .is_centered = true });
		cx += wide + 6;
	}
}

fn void draw_slider(Action action, Box box, int pct, String name)
{
	Palette* p = &app.look.palette;
	ulong id = add_part({ .action = action, .role = BUTTON, .box = box, .takes_focus = true }, name);
	Light light = light_of(id);
	float track_x = box.x + 8;
	float track_w = math::max(1.0f, box.width - 16);
	float mid_y = render::snap(box.y + box.height / 2);
	float ratio = (float)math::clamp(pct, 0, 100) / 100.0f;
	float thumb_x = track_x + track_w * ratio;

	// Track
	render::fill({ track_x, mid_y - 3, track_w, 6 }, p.field, 3);
	render::outline({ track_x, mid_y - 3, track_w, 6 }, p.hairline, 3, hair());
	if (ratio > 0) render::fill({ track_x, mid_y - 3, track_w * ratio, 6 }, p.accent, 3);

	// Thumb
	float r = (app.drag.kind == SLIDER || light.hover > 0) ? 9.0f : 8.0f;
	Box thumb = { thumb_x - r, mid_y - r, r * 2, r * 2 };
	render::fill(thumb, p.accent, r);
	render::outline(thumb, p.on_accent, r, 1.5f);
}

fn float draw_settings_appearance(float left, float y, float width)
{
	Palette* p = &app.look.palette;
	float inner_x = left + 16;
	float inner_w = width - 32;
	if (p.is_contrast)
	{
		String note = "Windows contrast theme is active. Colors and effects follow Windows automatically (W1).";
		float note_h = math::ceil(render::text_size(note, { .wraps = true }, inner_w).y);
		float card_h = 14 + 26 + 24 + 8 + note_h + 16;
		settings_card({ left, y, width, card_h });
		float cy = settings_section_title("Appearance", inner_x, y + 14, inner_w);
		render::text("Text size", { inner_x, cy, 160, 22 }, p.muted);
		render::text(string::tformat("%d%% (from Windows)", (int)math::round(app.look.text_scale * 100)), { inner_x + 168, cy, inner_w - 168, 22 }, p.text);
		cy += 24 + 8;
		wrapped(note, { inner_x, cy, inner_w, 80 }, p.muted);
		return y + card_h;
	}

	String[13] theme_labels = {
		"System", "Light", "Dark",
		"Nord", "Latte", "Frappé", "Macchiato", "Mocha",
		"Aurora", "Ember", "Grove", "Parchment", "Sakura"
	};
	String[13] theme_keys = {
		"", "light", "dark",
		"nord", "catppuccin-latte", "catppuccin-frappe", "catppuccin-macchiato", "catppuccin-mocha",
		"aurora", "ember", "grove", "parchment", "sakura"
	};
	String[6] backdrop_labels = { "System", "Acrylic", "Mica", "Mica Alt", "Glass", "None" };
	String[6] backdrop_keys = { "", "acrylic", "mica", "mica-alt", "glass", "none" };
	String[3] text_labels = { "Default", "Light", "Dark" };
	String[3] text_keys = { "", "light", "dark" };

	float themes_h = measure_chips(inner_w, &theme_labels);
	float backdrops_h = measure_chips(inner_w, &backdrop_labels);
	bool wraps_accents = inner_w < 350;
	float accent_h = wraps_accents ? 68 : 32;
	float card_h = 14 + 26 + (22 + themes_h + 12) + (22 + backdrops_h + 12) + (22 + 28 + 12)
		+ (22 + accent_h + 12) + (22 + 28 + 12) * 3 + 24 + 16;
	settings_card({ left, y, width, card_h });

	float cy = settings_section_title("Appearance", inner_x, y + 14, inner_w);

	// Theme
	render::text("Theme", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	cy = settings_key_chips(SET_THEME, inner_x, cy, inner_w, &theme_labels, &theme_keys, app.settings.theme) + 12;

	// Backdrop
	render::text("Backdrop", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	cy = settings_key_chips(SET_BACKDROP, inner_x, cy, inner_w, &backdrop_labels, &backdrop_keys, app.settings.backdrop) + 12;

	// Transparency slider (0-100%)
	int pct = app.look.transparency;
	render::text(string::tformat("Transparency (%d%%)", pct), { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	float slider_w = math::min(300.0f, math::max(140.0f, inner_w - 52));
	draw_slider(SET_OPACITY, { inner_x, cy, slider_w, 28 }, pct, "Transparency");
	render::text(string::tformat("%d%%", pct), { inner_x + slider_w + 10, cy, 42, 28 }, p.muted);
	cy += 28 + 12;

	// Accent color
	render::text("Accent color", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	float sys_w = math::ceil(render::text_size("System").x) + 24;
	bool is_sys_accent = app.settings.accent.len == 0;
	Box sys_box = { inner_x, cy + 2, sys_w, 28 };
	ulong sys_id = add_part({ .action = SET_ACCENT, .key = "", .role = RADIO, .box = sys_box, .is_on = is_sys_accent, .takes_focus = true }, "System accent");
	plate(sys_id, sys_box, 6, CHOICE, is_sys_accent);
	render::text("System", sys_box, is_sys_accent ? p.on_accent : p.text, { .is_centered = true });

	float sx = wraps_accents ? inner_x : inner_x + sys_w + 8;
	float sy = wraps_accents ? cy + 36 : cy;
	foreach (i, tint : look::Tint::values)
	{
		Box b = { sx + (float)i * 33, sy, 31, 32 };
		bool is_on = app.settings.accent == tint.name;
		ulong id = add_part({ .action = SET_ACCENT, .key = tint.name, .role = RADIO, .box = b, .is_on = is_on, .takes_focus = true }, string::tformat("Accent %s", tint.name));
		plate(id, b, 6, ROW, false);
		render::fill(b.inset(8, 8.5f), look::accent_of(tint), 8);
		if (is_on) render::outline(b.inset(3, 3.5f), p.text, 13, 2);
	}
	cy += accent_h + 12;

	// Text color (Default, Light, Dark)
	render::text("Text color", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	cy = settings_key_chips(SET_TEXT_COLOR, inner_x, cy, inner_w, &text_labels, &text_keys, app.settings.text_color) + 12;

	// Animation effects
	render::text("Animation effects", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	settings_choices(SET_ANIMATION, inner_x, cy, (String[]) { "System", "On", "Off" }, (String[]) { "", "on", "off" }, app.settings.animation);
	cy += 28 + 12;

	// Transparency effects
	render::text("Transparency effects", { inner_x, cy, inner_w, 20 }, p.text, { .size = 12 });
	cy += 22;
	settings_choices(SET_TRANSPARENCY, inner_x, cy, (String[]) { "System", "On", "Off" }, (String[]) { "", "on", "off" }, app.settings.transparency);
	cy += 28 + 12;

	// Text size (from Windows)
	render::text("Text size", { inner_x, cy, 120, 22 }, p.muted);
	render::text(string::tformat("%d%% (from Windows)", (int)math::round(app.look.text_scale * 100)), { inner_x + 128, cy, inner_w - 128, 22 }, p.text);
	return y + card_h;
}
