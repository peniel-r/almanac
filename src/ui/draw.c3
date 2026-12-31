// One frame: the header, the sidebar, the view and the to-dos.
module almanac::app;
import almanac::data, almanac::dates, almanac::edit, almanac::form, almanac::look, almanac::render, almanac::ui, almanac::win;
import std::math, std::sort;

const float HEADER = 48;
const float SIDEBAR = 208;
const float TODO_WIDTH = 248;
const float HOUR = 48;
const float GUTTER = 52;     // The hours at the left of the days
const float WEEKDAY_ROW = 54;
const float BAR = 22;        // An event of a whole day
const float TODO_ROW = 34;
const int WHOLE_DAY = 1_000_000; // Added to the number of an occurrence that cannot be dragged
const int AGENDA_DAYS = 60;
const int MOST_BARS = 4;

Entry blank; // For what is being made with the mouse

fn bool has_sidebar() => app.width >= 620;
fn bool has_todo_panel() => app.width >= 800;

fn Box view_box()
{
	float left = has_sidebar() ? SIDEBAR : 0;
	float right = has_todo_panel() ? TODO_WIDTH : 0;
	return { left, HEADER, math::max(1.0f, app.width - left - right), math::max(1.0f, app.height - HEADER) };
}

// Draws the window. Whether another frame is needed is in app.is_moving, and when at the latest in app.wake_at
fn void? frame()
{
	double now = win::seconds();
	app.dt = app.is_moving ? math::clamp((float)(now - app.time), 0.001f, 0.050f) : 1.0f / 60;
	app.time = now;
	app.is_moving = false;
	app.is_dirty = false;
	app.wake_at = 0;
	app.frames++;
	@pool()
	{
		draw()!;
	};
	app.must_jump = false;
	for (sz i = app.places.len(); i > 0; i--) if (app.places[i - 1].frame != app.frames) app.places.remove_at(i - 1);
}

fn void? draw()
{
	Palette* p = &app.look.palette;
	step_lights();
	app.parts.clear();
	app.clip = { 0, 0, app.width, app.height };
	app.scroll_now = null;
	app.caret = {};
	tick(&app.grid_scroll, 1);
	tick(&app.list_scroll, 1);
	tick(&app.todo_scroll, 1);
	tick(&app.settings_scroll, 1);
	if (app.slide.is_on)
	{
		tick(&app.slide.way, 72);
		if (app.slide.way.value == 1) app.slide.is_on = false;
	}

	bool shines = app.look.is_translucent && app.look.backdrop != NONE && !p.is_contrast;
	float default_header = app.look.backdrop == GLASS ? 0.78f : (app.look.backdrop == MICA || app.look.backdrop == MICA_ALT) ? 0.85f : 0.90f;
	float body_alpha = app.look.transparency > 0 ? (float)(100 - app.look.transparency) / 100.0f : 1.0f;
	float header_alpha = app.look.transparency > 0 ? body_alpha : default_header;
	render::begin(shines ? 0 : p.pastel);
	render::fill({ 0, 0, app.width, HEADER }, shines ? look::with_opacity(p.frost, header_alpha) : p.frost);
	render::fill({ 0, HEADER, app.width, app.height - HEADER }, (shines && body_alpha < 1) ? look::with_opacity(p.pastel, body_alpha) : p.pastel);

	// Below a question, everything steps back to 40% (M6). What opened it stays as it is
	float veil = app.question.surface.is_visible() ? math::clamp(app.question.surface.y.value, 0.0f, 1.0f) : 0;
	if (p.is_contrast) veil = 0;
	if (veil > 0) render::layer({ 0, 0, app.width, app.height }, 1 - 0.6f * veil);
	draw_header();
	if (app.in_settings)
	{
		draw_settings_page();
	}
	else
	{
		draw_view_area();
		if (has_sidebar()) draw_sidebar();
		if (has_todo_panel()) draw_todos();
		draw_dragged();
	}
	if (veil > 0) render::unlayer();

	draw_popup();
	draw_question();
	draw_focus();
	draw_tip();
	render::end()!;
}

fn Box placed(ulong id, Box to) // Where it is now, on its way there
{
	if (app.is_picture) return to;
	Place* place = find_place(id);
	if (!place)
	{
		Place fresh = { .id = id };
		app.places.push(fresh);
		place = app.places.get_ref(app.places.len() - 1);
		place.set(to);
	}
	if (app.must_jump) place.set(to);
	if (place.frame != app.frames)
	{
		if (place.x.target != to.x || place.y.target != to.y || place.width.target != to.width || place.height.target != to.height)
		{
			float dx = to.x - place.x.value;
			float dy = to.y - place.y.value;
			float grows = math::max(math::abs(to.width - place.width.value), math::abs(to.height - place.height.value));
			float seconds = look::seconds_for(math::max(math::sqrt(dx * dx + dy * dy), grows), app.look.is_animated);
			bool is_arc = math::abs(dx) > 1 && math::abs(dy) > 1;
			place.x.aim(to.x, seconds);
			place.y.aim(to.y, is_arc ? seconds * look::ARC_LEAD : seconds);
			place.width.aim(to.width, seconds);
			place.height.aim(to.height, seconds);
		}
		tick(&place.x, 1);
		tick(&place.y, 1);
		tick(&place.width, 1);
		tick(&place.height, 1);
		place.frame = app.frames;
	}
	return { place.x.value, place.y.value, place.width.value, place.height.value };
}

fn void Place.set(&self, Box to)
{
	self.x.set(to.x);
	self.y.set(to.y);
	self.width.set(to.width);
	self.height.set(to.height);
}

fn Place* find_place(ulong id)
{
	foreach (&place : app.places) if (place.id == id) return place;
	return null;
}

// ---- The header

fn void draw_header()
{
	Palette* p = &app.look.palette;
	float y = 8;
	tool(PREVIOUS, { 10, y, 32, 32 }, BACK, "Back");
	button(TODAY, { 44, y, 64, 32 }, "Today", TOOL);
	tool(NEXT, { 110, y, 32, 32 }, FORWARD, "Forward");

	// Titles only fade when the view changes (V7)
	Style style = { .size = 16, .is_strong = true };
	float right = app.width - 10;
	float tab_width = math::clamp((right - 66 - 16 - 148) / View::len - 2, 40.0f, 72.0f); // Smaller in a narrow window
	float left = right - 66 - 16 - (tab_width + 2) * View::len;
	Box title = { 152, y, math::max(0.0f, math::min(210.0f, left - 160)), 32 };
	if (title.width < 90) title.width = 0; // The sidebar or the days say it, too
	float way = app.slide.is_on ? app.slide.way.value : 1;
	String old = title_of(app.slide.view, app.slide.day);
	String fresh = title_of(app.view, app.day);
	if (title.width == 0)
	{
		fresh = title_of(app.view, app.day);
	}
	else if (app.slide.is_on && old != fresh)
	{
		render::text(old, title, look::with_opacity(p.text, math::clamp(1 - way * 1.5f, 0.0f, 1.0f)), style);
		render::text(fresh, title, look::with_opacity(p.text, math::clamp(way * 1.5f - 0.5f, 0.0f, 1.0f)), style);
	}
	else
	{
		render::text(fresh, title, p.text, style);
	}
	add_part({ .role = TEXT, .box = title, .id = 1 }, fresh);

	tool(SETTINGS, { right - 32, y, 32, 32 }, SLIDERS, "Settings");
	tool(NEW_EVENT, { right - 66, y, 32, 32 }, PLUS, "New event (N)");

	// The current view is cut out of the pastel and stands in the frost (M5)
	Box current = { left + (tab_width + 2) * app.view.ordinal, 8, tab_width, HEADER - 8 };
	if (app.must_jump && app.frames < 3) app.tab_x.set(0);
	if (app.tab_width.value == 0 || app.tab_width.target != app.width) // The window has another size: it does not move
	{
		app.tab_x.set(current.x);
		app.tab_width.set(app.width);
	}
	if (app.tab_x.target != current.x) app.tab_x.aim(current.x, look::seconds_for(current.x - app.tab_x.value, app.look.is_animated));
	tick(&app.tab_x, 1);
	Box tab = { app.tab_x.value, 5, tab_width, HEADER - 5 };
	float line = hair();
	render::clip({ tab.x, 0, tab_width, HEADER });
	render::fill({ tab.x, tab.y, tab_width, HEADER + 10 }, p.pastel, 8);
	render::outline({ tab.x, tab.y, tab_width, HEADER + 10 }, p.hairline, 8, line);
	render::unclip();
	render::fill({ 0, HEADER - line, tab.x, line }, p.hairline);
	render::fill({ tab.right(), HEADER - line, app.width - tab.right(), line }, p.hairline);
	foreach (i, view : View::values)
	{
		Box box = { left + (tab_width + 2) * (float)i, y, tab_width, 32 };
		bool is_on = view == app.view;
		ulong id = add_part({ .action = SHOW_VIEW, .value = i, .role = TAB, .box = box, .is_on = is_on, .takes_focus = true }, view.title);
		if (!is_on) plate(id, box, 6, ROW, false);
		render::text(view.title, box, is_on ? p.text : p.muted, { .is_strong = is_on, .is_centered = true });
	}
}

fn String title_of(View view, int day)
{
	if (view == DAY) return form::long_day(day);
	if (view != WEEK) return form::month_and_year(day);
	int first = dates::week_start(day);
	Date a = dates::date_of(first);
	Date b = dates::date_of(first + 6);
	if (a.month == b.month) return form::month_and_year(first);
	return string::tformat("%s – %s %d", form::MONTHS[a.month - 1][:3], form::MONTHS[b.month - 1][:3], b.year);
}

// ---- The sidebar

fn void draw_sidebar()
{
	Palette* p = &app.look.palette;
	float line = hair();
	Box box = { 0, HEADER, SIDEBAR, app.height - HEADER };
	render::fill({ box.right() - line, box.y, line, box.height }, p.hairline);

	// The month
	float y = HEADER + 12;
	render::text(form::month_and_year(app.day), { 16, y, 170, 20 }, p.text, { .is_strong = true });
	y += 24;
	const float CELL = 26;
	for (int i = 0; i < 7; i++) render::text(form::WEEKDAYS[i][:2], { 12 + (float)i * CELL, y, CELL, 18 }, p.muted, { .size = 12, .is_centered = true });
	y += 20;
	int month = dates::date_of(app.day).month;
	int first = dates::week_start(dates::month_start(app.day));
	if (app.view == WEEK)
	{
		int row = (app.day - first) / 7;
		Box week = placed(2, { 12, y + (float)row * 25, 7 * CELL, 24 });
		if (p.is_contrast) { render::outline(week, p.text, 6, hair()); } else { render::fill(week, look::with_opacity(p.accent, 0.14f), 6); }
	}
	for (int i = 0; i < 42; i++)
	{
		int day = first + i;
		Box cell = { 12 + (float)(i % 7) * CELL, y + (float)(i / 7) * 25, CELL, 24 };
		bool is_chosen = day == app.day;
		ulong id = add_part({ .action = DAY, .value = day, .key = "mini", .role = BUTTON, .box = cell, .is_on = is_chosen,
			.takes_focus = is_chosen }, form::long_day(day)); // One stop for the Tab key; the arrows move it
		plate(id, cell.inset(1, 0), 6, ROW, is_chosen);
		uint color = is_chosen ? p.on_accent : dates::date_of(day).month == month ? p.text : p.muted;
		render::text(string::tformat("%d", dates::date_of(day).day), cell, color, { .size = 12, .is_strong = day == app.today, .is_centered = true });
		if (day == app.today && !is_chosen) render::outline(cell.inset(1, 0), p.is_contrast ? p.text : p.accent, 6, hair());
	}
	y += 6 * 25 + 14;

	render::text("Calendars", { 16, y, 120, 24 }, p.muted, { .size = 12, .is_strong = true });
	tool(NEW_CALENDAR, { SIDEBAR - 12 - 28, y - 2, 28, 28 }, PLUS, "New calendar");
	y += 28;
	float bottom = app.height - 8 - 34 * (float)count_messages();
	if (app.is_open)
	{
		app.clip = { 0, y, SIDEBAR, math::max(0.0f, bottom - y) };
		render::clip(app.clip);
		foreach (&c : app.store.entries[Kind.CALENDAR.ordinal])
		{
			Shades s = look::shades_of(look::tint_named(c.color), p);
			draw_check(CALENDAR, c.id, { 8, y, SIDEBAR - 8 - 42, 30 }, c.title, !app.settings.is_hidden(c.id), p.is_contrast ? p.accent : s.edge);
			ulong id = add_part({ .action = EDIT_CALENDAR, .key = c.id, .role = BUTTON, .box = { SIDEBAR - 12 - 28, y + 1, 28, 28 }, .takes_focus = true,
				.has_tip = true }, string::tformat("Change %s", c.title));
			plate(id, { SIDEBAR - 12 - 28, y + 1, 28, 28 }, 6, TOOL, false);
			draw_icon(DOTS, { SIDEBAR - 12 - 28, y + 1, 28, 28 }, p.muted);
			y += 32;
		}
		render::unclip();
		app.clip = { 0, 0, app.width, app.height };
	}

	// What needs a look
	y = bottom;
	if (app.trouble.len > 0)
	{
		add_part({ .role = TEXT, .box = { 8, y, SIDEBAR - 16, 30 }, .id = 3 }, app.trouble);
		message({ 8, y, SIDEBAR - 16, 30 }, app.trouble, p.negative);
		y += 34;
	}
	if (!app.is_open) return;
	sz conflicts = app.store.conflicts.len();
	if (conflicts > 0)
	{
		y = draw_notice(CONFLICTS, y, conflicts == 1 ? "1 entry has two versions" : string::tformat("%d have two versions", conflicts));
	}
	sz lines = count_unreadable();
	if (lines > 0) draw_notice(UNREADABLE, y, lines == 1 ? "1 line is not readable" : string::tformat("%d lines are not readable", lines));
}

fn float draw_notice(Action action, float y, String text)
{
	Box box = { 8, y, SIDEBAR - 16, 30 };
	ulong id = add_part({ .action = action, .role = BUTTON, .box = box, .takes_focus = true }, text);
	message(box, text, app.look.palette.negative);
	plate(id, box, 6, ROW, false);
	return y + 34;
}

fn sz count_unreadable()
{
	sz count;
	if (app.is_open) foreach (&lines : app.store.problems) count += lines.len();
	return count;
}

fn int count_messages()
{
	return (app.trouble.len > 0 ? 1 : 0) + (app.is_open && app.store.conflicts.len() > 0 ? 1 : 0) + (count_unreadable() > 0 ? 1 : 0);
}

// ---- The view, and the one it replaces

fn int first_shown() => app.view == MONTH ? dates::week_start(dates::month_start(app.day)) : first_day(app.view, app.day);
fn int last_shown() => first_shown() + (app.view == DAY ? 0 : app.view == WEEK ? 6 : app.view == MONTH ? 41 : AGENDA_DAYS - 1);

fn void draw_view_area()
{
	Box box = view_box();
	if (!app.slide.is_on)
	{
		draw_view(app.view, app.day, box);
		return;
	}
	// Both move by 72 px, not by their whole width. The old one is gone after two thirds, the new one begins after one
	float way = app.slide.way.value;
	float direction = app.slide.direction;
	render::clip(box);
	float old = math::clamp(1 - way * 1.5f, 0.0f, 1.0f);
	if (old > 0)
	{
		app.is_picture = true;
		render::layer(box, old);
		render::transform(-72 * way * direction, 0, 1, 1);
		draw_view(app.slide.view, app.slide.day, box);
		render::untransform();
		render::unlayer();
		app.is_picture = false;
	}
	render::layer(box, math::clamp(way * 1.5f - 0.5f, 0.0f, 1.0f));
	render::transform(72 * (1 - way) * direction, 0, 1, 1);
	draw_view(app.view, app.day, box);
	render::untransform();
	render::unlayer();
	render::unclip();
}

fn void draw_view(View view, int day, Box box)
{
	switch (view)
	{
		case DAY: draw_days(day, 1, box);
		case WEEK: draw_days(dates::week_start(day), 7, box);
		case MONTH: draw_month(day, box);
		case AGENDA: draw_agenda(day, box);
	}
}

// The occurrences to show, with what is being dragged at its new time. The caller frees them
fn Moments moments_of(int first, int last)
{
	Moments all;
	all.init(mem);
	if (app.is_open) data::occurrences(&all, &app.store, first, last);
	for (sz i = all.len(); i > 0; i--) if (app.settings.is_hidden(all[i - 1].entry.calendar)) all.remove_at(i - 1);
	bool is_changed;
	if (app.settings.holidays_us || app.settings.holidays_mx)
	{
		data::append_holidays(&all, first, last, app.settings.holidays_us, app.settings.holidays_mx);
		is_changed = true;
	}
	if (app.is_picture)
	{
		if (is_changed) sort::quicksort(all.array_view(), &data::by_start);
		return all;
	}
	Drag* drag = &app.drag;
	if (drag.kind == MOVE || drag.kind == RESIZE)
	{
		foreach (&m : all)
		{
			if (m.number != drag.number || m.entry.id != drag.id) continue;
			m.start = drag.start;
			m.end = drag.end;
			is_changed = true;
		}
	}
	long from = dates::moment_of(first, 0);
	long to = dates::moment_of(last + 1, 0);
	if (drag.kind == CREATE || (drag.kind == TODO && drag.has_target))
	{
		blank.kind = EVENT;
		blank.calendar = first_calendar(); // As it will have. Not a copy: only for this frame
		all.push({ .entry = &blank, .start = drag.start, .end = drag.end });
		is_changed = true;
	}
	Popup* popup = &app.popup;
	if (popup.surface.is_open && popup.is_new && popup.kind == EVENT && popup.entry.start < to && popup.entry.end > from)
	{
		all.push({ .entry = &popup.entry, .start = popup.entry.start, .end = popup.entry.end });
		is_changed = true;
	}
	if (is_changed) sort::quicksort(all.array_view(), &data::by_start);
	return all;
}

fn uint tint_of(Entry* e, Shades* shades)
{
	Tint tint = BLUE;
	if (e.calendar == data::HOLIDAY_US)
	{
		tint = BLUE;
	}
	else if (e.calendar == data::HOLIDAY_MX)
	{
		tint = GREEN;
	}
	else if (app.is_open && e.calendar.len > 0)
	{
		Entry* c = app.store.find(CALENDAR, e.calendar);
		if (c) tint = look::tint_named(c.color);
	}
	*shades = look::shades_of(tint, &app.look.palette);
	return shades.edge;
}

fn bool is_dragged(Moment* m)
{
	return !app.is_picture && app.drag.kind == MOVE && m.number == app.drag.number && m.entry.id == app.drag.id;
}

fn String name_of(Moment* m, int day)
{
	String title = m.entry.title.len > 0 ? m.entry.title : "New event";
	return string::tformat("%s, %s, %s%s%s", title, form::long_day(day), form::span_text(m.start, m.end, m.entry.all_day),
		m.entry.place.len > 0 ? ", " : "", m.entry.place);
}

// ---- Day and week

fn void draw_days(int first, int count, Box box)
{
	Palette* p = &app.look.palette;
	float line = hair();
	Moments moments = moments_of(first, first + count - 1);
	defer moments.free();
	float column = (box.width - GUTTER) / count;

	// Days
	for (int i = 0; i < count; i++)
	{
		int day = first + i;
		Box head = { box.x + GUTTER + column * i, box.y, column, WEEKDAY_ROW };
		bool is_today = day == app.today;
		ulong id = add_part({ .action = DAY, .value = day, .role = BUTTON, .box = head.inset(2, 2), .takes_focus = count > 1 }, form::long_day(day));
		if (count > 1) plate(id, head.inset(2, 2), 6, ROW, false);
		render::text(form::WEEKDAYS[dates::weekday(day)][:3], { head.x, head.y + 5, column, 16 }, p.muted, { .size = 12, .is_centered = true });
		Box number = { head.x + column / 2 - 17, head.y + 22, 34, 27 };
		if (is_today) render::fill(number, p.accent, 13.5f);
		render::text(string::tformat("%d", dates::date_of(day).day), number, is_today ? p.on_accent : p.text,
			{ .size = 17, .is_strong = is_today, .is_centered = true });
	}

	// Events of whole days
	int[MOST_BARS] taken = { [0 .. MOST_BARS - 1] = int::min };
	int rows;
	int hidden;
	float y = box.y + WEEKDAY_ROW;
	Moments timed;
	timed.init(tmem);
	foreach (&m : moments)
	{
		if (!m.entry.all_day && m.end - m.start < dates::DAY_MINUTES)
		{
			timed.push(*m);
			continue;
		}
		int from = math::max(dates::day_in(m.start), first);
		int to = math::min(dates::day_in(m.end - 1), first + count - 1);
		int row;
		while (row < MOST_BARS && taken[row] >= from) row++;
		if (row == MOST_BARS)
		{
			hidden++;
			continue;
		}
		taken[row] = to;
		rows = math::max(rows, row + 1);
		Box bar = { box.x + GUTTER + column * (float)(from - first) + 2, y + (BAR + 2) * row, column * (float)(to - from + 1) - 4, BAR };
		draw_event(m, bar, ui::id_of(EVENT, m.number, m.entry.id), (long)m.number + WHOLE_DAY, from);
	}
	if (hidden > 0) render::text(string::tformat("+%d", hidden), { box.x, y, GUTTER - 8, BAR }, p.muted, { .size = 12, .is_centered = true });
	float bars = rows > 0 ? (BAR + 2) * rows + 4 : 0;

	// Hours
	Box grid = { box.x, y + bars, box.width, math::max(1.0f, box.bottom() - y - bars) };
	render::fill({ grid.x, grid.y - line, grid.width, line }, p.hairline);
	float most = 24 * HOUR + 8 - grid.height;
	float scroll = math::clamp(app.grid_scroll.value, 0.0f, math::max(0.0f, most));
	float top = grid.y - render::snap(scroll) + 4;
	render::clip(grid);
	if (!app.is_picture)
	{
		app.grid = { grid.x + GUTTER, grid.y, grid.width - GUTTER, grid.height };
		app.grid_top = top;
		app.grid_first = first;
		app.grid_days = count;
		app.grid_most = most;
		app.clip = grid;
		app.scroll_now = &app.grid_scroll;
		add_part({ .action = GRID, .role = BUTTON, .box = { grid.x + GUTTER, top, grid.width - GUTTER, 24 * HOUR } }, "");
	}
	for (int hour = 0; hour <= 24; hour++)
	{
		float at = render::snap(top + HOUR * hour);
		if (at < grid.y - 20 || at > grid.bottom() + 20) continue;
		render::fill({ grid.x + GUTTER, at, grid.width - GUTTER, line }, look::with_opacity(p.hairline, p.is_contrast ? 1 : 0.6f));
		if (hour > 0 && hour < 24) render::text(form::time_text(hour * 60), { grid.x, at - 9, GUTTER - 4, 18 }, p.muted, { .size = 12, .is_centered = true });
	}
	for (int i = 0; i < count; i++) render::fill({ render::snap(grid.x + GUTTER + column * i), grid.y, line, grid.height }, look::with_opacity(p.hairline, p.is_contrast ? 1 : 0.6f));

	data::arrange(timed.array_view());
	foreach (&m : timed)
	{
		for (int day = math::max(dates::day_in(m.start), first); day <= dates::day_in(m.end == m.start ? m.end : m.end - 1) && day < first + count; day++)
		{
			long start = math::max(m.start, dates::moment_of(day, 0));
			long end = math::min(m.end, dates::moment_of(day + 1, 0));
			float width = (column - 8) / m.columns;
			Box b = {
				grid.x + GUTTER + column * (float)(day - first) + 2 + width * m.column, top + (float)dates::minute_in(start) * HOUR / 60 + 1,
				width - 2, math::max((float)(end - start) * HOUR / 60 - 2, 18.0f) };
			// Its place is kept without the scrolling, which it follows at once
			ulong id = ui::id_of(EVENT, (long)m.number + (long)(day - dates::day_in(m.start)) * 1000, m.entry.id);
			draw_event(m, b.moved(0, -top), id, m.number, day, top, m.end <= dates::moment_of(day + 1, 0));
		}
	}

	// Now
	if (app.today >= first && app.today < first + count)
	{
		float at = render::snap(top + (float)dates::minute_in(app.now) * HOUR / 60);
		float x = grid.x + GUTTER + column * (float)(app.today - first);
		render::fill({ x, at - 1, column, 2 }, p.accent);
		render::fill({ x - 4, at - 4, 8, 8 }, p.accent, 4);
	}
	draw_scroll_bar(grid, scroll, most);
	render::unclip();
	if (!app.is_picture)
	{
		app.clip = { 0, 0, app.width, app.height };
		app.scroll_now = null;
	}
}

fn void draw_scroll_bar(Box box, float scroll, float most) // Only shows where one is. The wheel and the keys scroll
{
	if (most <= 1) return;
	float size = math::max(24.0f, box.height * box.height / (box.height + most));
	render::fill({ box.right() - 6, box.y + 2 + (box.height - 4 - size) * scroll / most, 3, size }, look::with_opacity(app.look.palette.muted, 0.6f), 1.5f);
}

fn void draw_event(Moment* m, Box to, ulong id, long value, int day, float down = 0, bool can_grow = false)
{
	bool is_taken = is_dragged(m);
	Box box = (is_taken ? to : placed(id, to)).moved(0, down);
	id = add_part({ .id = id, .action = EVENT, .value = value, .key = m.entry.id, .role = ITEM, .box = box, .takes_focus = true, .can_grow = can_grow },
		name_of(m, day));
	if (is_taken) // It is under the pointer, see draw_dragged. This is where it will be
	{
		Place* place = find_place(id);
		if (place) place.frame = app.frames;
		render::outline(box, app.look.palette.is_contrast ? app.look.palette.text : app.look.palette.accent, 6, 2);
		return;
	}
	draw_event_box(m, box, id, dates::day_in(m.start) == day);
}

fn void draw_event_box(Moment* m, Box box, ulong id, bool begins = true)
{
	Palette* p = &app.look.palette;
	Shades s;
	tint_of(m.entry, &s);
	bool is_open = id != 0 && app.popup.surface.is_open && app.popup.origin == id;
	float strength = is_open ? 1 : light_of(id).hover; // The origin stays lit while its popup is open (V6)
	render::fill(box, s.plate, 5);
	if (p.is_contrast)
	{
		render::outline(box, strength > 0 ? p.accent : p.text, 5, strength > 0 ? 2 : hair());
	}
	else
	{
		render::fill({ box.x, box.y, 3, box.height }, s.edge, 1.5f);
		render::outline(box, look::with_opacity(s.edge, 0.56f * strength), 5, hair());
	}
	String title = m.entry.title.len > 0 ? m.entry.title : "New event";
	bool is_new = m.entry == &blank;
	if (is_new && app.drag.kind == TODO)
	{
		Entry* e = app.store.find(TODO, app.drag.id);
		if (e) title = e.title;
	}
	Box inner = { box.x + 8, box.y, box.width - 11, box.height };
	if (inner.width < 6) return;
	bool is_whole = m.entry.all_day;
	if (box.height < 34)
	{
		String text = is_whole || !begins || box.width < 90 ? title : string::tformat("%s %s", form::time_text(dates::minute_in(m.start)), title);
		render::text(text, inner, s.text, { .size = 12 });
		return;
	}
	render::text(title, { inner.x, inner.y + 3, inner.width, 16 }, s.text, { .size = 12, .is_strong = true });
	render::text(form::span_text(m.start, m.end, is_whole), { inner.x, inner.y + 18, inner.width, 15 }, s.text, { .size = 12 });
	if (box.height > 52 && m.entry.place.len > 0) render::text(m.entry.place, { inner.x, inner.y + 33, inner.width, 15 }, s.text, { .size = 12 });
}

fn long? moment_at(float x, float y, int least = 0, int most = 24 * 60 - 15) // To a quarter of an hour
{
	if ((app.view != DAY && app.view != WEEK) || app.grid_days == 0 || x < app.grid.x || x >= app.grid.right()) return NOT_FOUND~;
	int day = app.grid_first + (int)((x - app.grid.x) * app.grid_days / app.grid.width);
	int minute = (int)math::round((y - app.grid_top) * 4 / HOUR) * 15;
	return dates::moment_of(day, math::clamp(minute, least, most));
}

fn void draw_dragged() // Above everything else, on a raised surface (V8)
{
	Drag* drag = &app.drag;
	Palette* p = &app.look.palette;
	if ((drag.kind != MOVE && drag.kind != TODO) || !app.is_open) return;
	Box box = drag.box.moved(app.mouse_x - drag.from_x, app.mouse_y - drag.from_y);
	Entry* e = app.store.find(drag.kind == MOVE ? Kind.EVENT : Kind.TODO, drag.id);
	if (!e) return;
	shadow(box, 6, 10, 2, 0.22f);
	render::fill(box, p.pastel, 6);
	if (drag.kind == TODO)
	{
		render::outline(box, p.hairline, 6, hair());
		render::text(e.title, { box.x + 12, box.y, box.width - 20, box.height }, p.text);
		return;
	}
	Moment m = { .entry = e, .start = drag.start, .end = drag.end };
	draw_event_box(&m, box, 0);
	render::outline(box, p.hairline, 6, hair());
	// After letting go, it goes on from here
	foreach (&place : app.places)
	{
		if (place.id != app.pressed) continue;
		float down = app.view == MONTH ? 0 : app.grid_top;
		place.x.set(box.x);
		place.y.set(box.y - down);
	}
}

// ---- Month

fn void draw_month(int day, Box box)
{
	Palette* p = &app.look.palette;
	float line = hair();
	int first = dates::week_start(dates::month_start(day));
	int month = dates::date_of(day).month;
	Moments moments = moments_of(first, first + 41);
	defer moments.free();
	const float HEAD = 26;
	float width = box.width / 7;
	float height = (box.height - HEAD) / 6;
	for (int i = 0; i < 7; i++)
	{
		render::text(form::WEEKDAYS[i][:3], { box.x + width * i, box.y, width, HEAD }, p.muted, { .size = 12, .is_centered = true });
	}
	if (!app.is_picture)
	{
		app.cells = { box.x, box.y + HEAD, box.width, box.height - HEAD };
		app.cells_first = first;
	}
	int fits = math::max(0, (int)((height - 28) / BAR));
	for (int i = 0; i < 42; i++)
	{
		int at = first + i;
		Box cell = { render::snap(box.x + width * (float)(i % 7)), render::snap(box.y + HEAD + height * (float)(i / 7)), width, height };
		add_part({ .action = CELL, .value = at, .role = BUTTON, .box = cell }, "");
		render::fill({ cell.x, cell.y, width + 1, line }, p.hairline);
		if (i % 7 > 0) render::fill({ cell.x, cell.y, line, height + 1 }, p.hairline);
		bool is_today = at == app.today;
		Box number = { cell.x + 4, cell.y + 3, 28, 22 };
		ulong id = add_part({ .action = DAY, .value = at, .role = BUTTON, .box = number, .takes_focus = true }, form::long_day(at));
		plate(id, number, 6, ROW, false);
		if (is_today) render::fill(number, p.accent, 11);
		render::text(string::tformat("%d", dates::date_of(at).day), number,
			is_today ? p.on_accent : dates::date_of(at).month == month ? p.text : p.muted, { .is_strong = is_today, .is_centered = true });

		int count;
		foreach (&m : moments) if (is_on_day(m, at)) count++;
		int shown = count > fits ? fits - 1 : count;
		int row;
		foreach (&m : moments)
		{
			if (row >= shown) break;
			if (!is_on_day(m, at)) continue;
			Box chip = { cell.x + 3, cell.y + 27 + BAR * row, width - 6, BAR - 2 };
			draw_event(m, chip, ui::id_of(EVENT, (long)m.number + (long)(at - dates::day_in(m.start)) * 1000, m.entry.id), m.number, at);
			row++;
		}
		if (count > shown) render::text(string::tformat("+%d", count - shown), { cell.x + width - 40, cell.y + 3, 34, 22 }, p.muted, { .size = 12, .is_centered = true });
	}
}

fn bool is_on_day(Moment* m, int day)
{
	return m.start < dates::moment_of(day + 1, 0) && (m.end > dates::moment_of(day, 0) || m.start == dates::moment_of(day, 0));
}

fn int? cell_at(float x, float y)
{
	if (!app.cells.has(x, y)) return NOT_FOUND~;
	return app.cells_first + (int)((y - app.cells.y) * 6 / app.cells.height) * 7 + (int)((x - app.cells.x) * 7 / app.cells.width);
}

// ---- Agenda

fn void draw_agenda(int first, Box box)
{
	Palette* p = &app.look.palette;
	Moments moments = moments_of(first, first + AGENDA_DAYS - 1);
	defer moments.free();
	float scroll = app.is_picture ? 0 : render::snap(app.list_scroll.value);
	float y = box.y + 12 - scroll;
	render::clip(box);
	if (!app.is_picture)
	{
		app.clip = box;
		app.scroll_now = &app.list_scroll;
	}
	float x = box.x + 16;
	float width = math::min(box.width - 32, 680.0f);
	bool is_empty = true;
	for (int day = first; day < first + AGENDA_DAYS; day++)
	{
		bool has_heading;
		foreach (&m : moments)
		{
			if (!is_on_day(m, day) || (day > first && dates::day_in(m.start) != day)) continue; // Several days are listed once
			if (!has_heading) y = agenda_heading(day, x, y, width);
			has_heading = true;
			Box row = { x, y, width, 34 };
			ulong id = add_part({ .action = EVENT, .value = m.number, .key = m.entry.id, .role = ITEM, .box = row, .takes_focus = true }, name_of(m, day));
			plate(id, row, 6, ROW, false);
			Shades s;
			tint_of(m.entry, &s);
			render::fill({ x + 14, y + 8, 3, 18 }, s.edge, 1.5f);
			render::text(form::span_text(m.start, m.end, m.entry.all_day), { x + 32, y, 124, 34 }, p.muted);
			render::text(m.entry.title.len > 0 ? m.entry.title : "New event", { x + 160, y, width - 160 - (m.entry.place.len > 0 ? 170 : 10), 34 }, p.text);
			render::text(m.entry.place, { x + width - 160, y, 150, 34 }, p.muted);
			y += 36;
		}
		if (app.is_open) foreach (&e : app.store.entries[Kind.TODO.ordinal])
		{
			if (e.done != data::NO_DAY || e.due == data::NO_DAY || (e.due != day && !(day == first && e.due < day && first <= app.today))) continue;
			if (!has_heading) y = agenda_heading(day, x, y, width);
			has_heading = true;
			Box row = { x, y, width, 34 };
			String when = e.due < app.today ? string::tformat("Overdue, %s", form::short_day(e.due)) : "To do";
			ulong id = add_part({ .action = TODO, .value = 1, .key = e.id, .role = ITEM, .box = row, .takes_focus = true },
				string::tformat("%s, %s", e.title, when));
			plate(id, row, 6, ROW, false);
			draw_finish(e, { x + 2, y + 3, 28, 28 }, 1);
			render::text(when, { x + 32, y, 124, 34 }, e.due < app.today ? p.negative : p.muted);
			render::text(e.title, { x + 160, y, width - 170, 34 }, p.text);
			y += 36;
		}
		if (has_heading)
		{
			y += 10;
			is_empty = false;
		}
	}
	if (is_empty) render::text("Nothing is planned in the next 60 days.", { x + 4, box.y + 12, width, 34 }, p.muted);
	render::unclip();
	if (app.is_picture) return;
	app.list_most = y + scroll - box.bottom();
	draw_scroll_bar(box, scroll, app.list_most);
	app.clip = { 0, 0, app.width, app.height };
	app.scroll_now = null;
}

fn float agenda_heading(int day, float x, float y, float width)
{
	Palette* p = &app.look.palette;
	String text = form::long_day(day);
	if (day == app.today) text = string::tformat("Today, %s", text);
	if (day == app.today + 1) text = string::tformat("Tomorrow, %s", text);
	render::text(text, { x + 8, y, width, 28 }, p.text, { .size = 14, .is_strong = true });
	return y + 30;
}

// ---- To-dos

fn void draw_finish(Entry* e, Box box, long value)
{
	ulong id = add_part({ .action = FINISH, .value = value, .key = e.id, .role = CHECK, .box = box, .is_on = e.done != data::NO_DAY,
		.scroll = app.scroll_now }, string::tformat("Done: %s", e.title)); // Space does the same on the row
	draw_box({ box.x + (box.width - 18) / 2, box.y + (box.height - 18) / 2, 18, 18 }, e.done != data::NO_DAY, app.look.palette.accent, id);
}

fn void draw_todos()
{
	Palette* p = &app.look.palette;
	Box box = { app.width - TODO_WIDTH, HEADER, TODO_WIDTH, app.height - HEADER };
	render::fill({ box.x, box.y, hair(), box.height }, p.hairline);
	float x = box.x + 8;
	float width = box.width - 16;
	render::text("To do", { x + 8, box.y + 10, 120, 24 }, p.text, { .size = 14, .is_strong = true });
	draw_field(ADD, { x, box.y + 40, width, FIELD_HEIGHT }, "Add a to-do");
	if (!app.is_open) return;

	Box list = { box.x + 1, box.y + 80, box.width - 1, math::max(1.0f, box.height - 80) };
	render::clip(list);
	app.clip = list;
	app.scroll_now = &app.todo_scroll;
	float top = list.y + 2 - render::snap(math::clamp(app.todo_scroll.value, 0.0f, math::max(0.0f, app.todo_most)));

	const float FADES = 0.120f; // Then, after 90 ms, the others close the gap (V9)
	for (sz i = app.ghosts.len(); i > 0; i--)
	{
		Ghost* ghost = app.ghosts.get_ref(i - 1);
		ghost.age += app.dt;
		app.is_moving = true;
		if (ghost.age < FADES + 0.090f) continue;
		ghost.title.free(mem);
		app.ghosts.remove_at(i - 1);
	}

	float y = 0;
	int done;
	foreach (&e : app.store.entries[Kind.TODO.ordinal])
	{
		if (e.done != data::NO_DAY)
		{
			done++;
			continue;
		}
		foreach (&ghost : app.ghosts) if (math::abs(ghost.y - y) < 1) y += TODO_ROW + 2;
		y = draw_todo(e, x, y, width, top);
	}
	foreach (&ghost : app.ghosts)
	{
		if (ghost.age > FADES) continue;
		float way = ghost.age / FADES;
		float scale = 1 - 0.06f * way;
		Box row = { x, top + ghost.y, width, TODO_ROW };
		render::layer(row, 1 - way);
		render::transform(row.x + row.width * (1 - scale) / 2, row.y + row.height * (1 - scale) / 2, scale, scale);
		draw_box({ 5, 8, 18, 18 }, ghost.is_done, p.accent, 0);
		render::text(ghost.title, { 32, 0, width - 40, TODO_ROW }, p.text, { .is_struck = ghost.is_done });
		render::untransform();
		render::unlayer();
	}
	if (y == 0 && app.ghosts.len() == 0)
	{
		render::text("Nothing to do.", { x + 8, top, width, TODO_ROW }, p.muted);
		y = TODO_ROW + 2;
	}
	if (done > 0)
	{
		y += 6;
		Box row = placed(4, { x, y, width, 30 }).moved(0, top);
		String text = string::tformat(app.shows_done ? "Hide %d done" : "Show %d done", done);
		ulong id = add_part({ .action = SHOW_DONE, .role = BUTTON, .box = row, .takes_focus = true }, text);
		plate(id, row, 6, ROW, false);
		render::text(text, { row.x + 8, row.y, row.width - 16, row.height }, p.muted, { .size = 12, .is_strong = true });
		y += 34;
		if (app.shows_done) foreach_r (&e : app.store.entries[Kind.TODO.ordinal]) if (e.done != data::NO_DAY) y = draw_todo(e, x, y, width, top);
	}
	app.todo_most = y - list.height + 10;
	draw_scroll_bar(list, app.todo_scroll.value, app.todo_most);
	render::unclip();
	app.clip = { 0, 0, app.width, app.height };
	app.scroll_now = null;
}

fn float draw_todo(Entry* e, float x, float y, float width, float top)
{
	Palette* p = &app.look.palette;
	ulong id = ui::id_of(TODO, 0, e.id);
	Box row = placed(id, { x, y, width, TODO_ROW }).moved(0, top);
	bool is_late = e.done == data::NO_DAY && e.due != data::NO_DAY && e.due < app.today;
	String due = e.due == data::NO_DAY || e.done != data::NO_DAY ? "" : e.due == app.today ? "Today" : form::short_day(e.due);
	String name = due.len == 0 ? e.title : string::tformat("%s, %s %s", e.title, is_late ? "overdue since" : "due", due);
	add_part({ .id = id, .action = TODO, .key = e.id, .role = ITEM, .box = row, .takes_focus = true }, name);
	plate(id, row, 6, ROW, false);
	draw_finish(e, { row.x, row.y + 3, 28, 28 }, 0);
	float used = 0;
	if (due.len > 0)
	{
		used = math::ceil(render::text_size(due, { .size = 12 }).x) + 6;
		render::text(due, { row.right() - used - 6, row.y, used + 2, TODO_ROW }, is_late ? p.negative : p.muted, { .size = 12 });
		if (is_late) // Not by color alone
		{
			draw_icon(WARNING, { row.right() - used - 26, row.y, 18, TODO_ROW }, p.negative);
			used += 20;
		}
	}
	render::text(e.title, { row.x + 32, row.y, row.width - 40 - used, TODO_ROW }, e.done != data::NO_DAY ? p.muted : p.text, { .is_struck = e.done != data::NO_DAY });
	return y + TODO_ROW + 2;
}
