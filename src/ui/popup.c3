// What comes and goes above the views: the popup of an entry, questions, and tooltips. Each grows out of what opened it and
// closes back into it (V6). They are drawn inside the window: with a backdrop of Windows they could not grow.
module almanac::app;
import almanac::data, almanac::dates, almanac::edit, almanac::form, almanac::look, almanac::render, almanac::ui, almanac::win;
import almanac::settings, std::math;

const float POPUP_WIDTH = 344;
const float FIELD_HEIGHT = 32;
const String[5] REPEATS = { "", "daily", "weekly", "monthly", "yearly" };
const String[5] REPEAT_NAMES = { "Never", "Daily", "Weekly", "Monthly", "Yearly" };
const int[5] REMINDS = { data::NO_REMINDER, 0, 10, 60, 1440 };
const String[5] REMIND_NAMES = { "None", "At the start", "10 min", "1 hour", "1 day" };

struct Surface
{
	bool is_open;
	Spring x;       // Progress from 0 to 1
	Spring y;
	Spring height;  // Follows the content
	Spring scroll;  // If the window is lower than that
	float most;
	Box origin;
	bool has_origin;
	bool is_layered;
	Box box;
}

enum PopupKind { EVENT, TODO, CALENDAR, SETTINGS }

struct Popup
{
	Surface surface;
	PopupKind kind;
	Entry entry;    // A copy that is being changed
	bool is_new;
	ulong origin;   // The part that opened it
	int on;         // Original day of the clicked occurrence, if repeating
	long occurrence_start;
	String problem; // A constant
}

enum QuestionKind { REMOVE, CONFLICT, SCOPE }

struct Question
{
	Surface surface;
	QuestionKind kind;
	ulong origin;
	ulong back;     // What had the focus
	Kind of;
	String id;      // Owned
	int on;         // Original day of the repeating occurrence
	long old_start; // Original start of the repeating occurrence
	Entry pending;  // Owned pending change for SCOPE
	bool closes_popup;
}

struct Tip
{
	Surface surface;
	ulong id;
	double since;
	String text;    // Owned
}

Tip tip;

// ---- The surface

fn void Surface.open(&self)
{
	if (!self.is_open && self.x.value == 0 && self.y.value == 0) self.height.set(0);
	self.is_open = true;
	self.aim(1);
}

fn void Surface.close(&self)
{
	self.is_open = false;
	self.aim(0);
}

fn void Surface.aim(&self, float to)
{
	bool is_animated = app.look.is_animated;
	float distance = self.has_origin ? math::max(self.box.width, self.box.height) : 0;
	float seconds = self.has_origin ? look::seconds_for(distance == 0 ? 400 : distance, is_animated) : is_animated ? 0.120f : 0;
	if (to == 0) seconds *= look::WAY_BACK;
	// The vertical axis leads on the way there, the other one on the way back, so it is the same arc (V5)
	self.x.aim(to, to == 0 ? seconds * look::ARC_LEAD : seconds);
	self.y.aim(to, to == 0 ? seconds : seconds * look::ARC_LEAD);
	app.is_dirty = true;
}

fn bool Surface.is_visible(&self) => self.is_open || self.x.value > 0.002f || self.y.value > 0.002f;

fn void Surface.put(&self, float width, float height) // Next to its origin, inside the window
{
	const float GAP = 8;
	Box o = self.origin;
	self.most = math::max(0.0f, height - (app.height - 2 * GAP));
	height -= self.most;
	if (self.scroll.target > self.most) self.scroll.set(self.most);
	float x = (app.width - width) / 2;
	float y = (app.height - height) / 2;
	if (self.has_origin)
	{
		bool is_below = o.y < HEADER || o.width > width; // A button of the header has it below, an event at its side
		x = is_below ? o.x : o.right() + GAP + width < app.width ? o.right() + GAP : o.x - GAP - width;
		y = is_below ? o.bottom() + GAP : o.y - GAP;
		if (x < GAP) x = o.x + o.width / 2 - width / 2;
	}
	x = math::clamp(x, GAP, math::max(GAP, app.width - width - GAP));
	y = math::clamp(y, GAP, math::max(GAP, app.height - height - GAP));
	self.box = { render::snap(x), render::snap(y), width, height };
}

// Draw between begin and end from 0, 0 on
fn void Surface.begin(&self, float radius)
{
	tick(&self.x, 400);
	tick(&self.y, 400);
	Box b = self.box;
	Grown g = self.has_origin ? look::grow_from(self.origin, b, self.x.value, self.y.value)
		: { .box = b, .x = b.x, .y = b.y, .scale_x = 1, .scale_y = 1, .opacity = math::clamp(self.y.value, 0.0f, 1.0f) };
	bool is_there = self.x.value == 1 && self.y.value == 1;
	if (!is_there) render::layer(g.box.inset(-24, -24), g.opacity);
	shadow(g.box, radius, 16, 4, 0.22f);
	render::fill(g.box, app.look.palette.frost, radius);
	render::outline(g.box, app.look.palette.hairline, radius, hair());
	render::clip(g.box);
	tick(&self.scroll, 1);
	float scroll = render::snap(self.scroll.value);
	render::transform(g.x, g.y - scroll * g.scale_y, g.scale_x, g.scale_y);
	app.offset_x = b.x;
	app.offset_y = b.y - scroll;
	app.scroll_now = &self.scroll;
	app.clip = b;
	if (is_there) return;
	self.is_layered = true;
}

fn void Surface.end(&self)
{
	render::untransform();
	draw_scroll_bar(self.box, self.scroll.value, self.most);
	render::unclip();
	app.scroll_now = null;
	if (self.is_layered) render::unlayer();
	self.is_layered = false;
	app.offset_x = app.offset_y = 0;
	app.clip = { 0, 0, app.width, app.height };
}

// ---- The popup

fn void load_popup(String key) // An empty key for a new one
{
	Popup* popup = &app.popup;
	popup.entry.free();
	popup.problem = "";
	Entry* e;
	if (key.len > 0 && app.is_open && popup.kind != SETTINGS) e = app.store.find((Kind)popup.kind.ordinal, key);
	popup.is_new = !e;
	popup.entry = e ? e.copy() : data::new_entry(popup.kind == SETTINGS ? Kind.TODO : (Kind)popup.kind.ordinal, "");
	if (!e && popup.kind == CALENDAR) data::set_text(&popup.entry.color, "blue");
	form::fill(&app.fields, &popup.entry);
}

fn bool find_occurrence(String key, long part_value, long* start, long* end)
{
	if (!app.is_open || key.len == 0 || part_value < 0) return false;
	int number = (int)(part_value >= WHOLE_DAY ? part_value - WHOLE_DAY : part_value);
	Moments moments = moments_of(first_shown(), last_shown());
	defer moments.free();
	foreach (&m : moments)
	{
		if (m.entry.id == key && m.number == number)
		{
			*start = m.start;
			*end = m.end;
			return true;
		}
	}
	return false;
}

fn void open_popup(PopupKind kind, ulong origin, String key, long part_value = -1)
{
	Popup* popup = &app.popup;
	if (popup.surface.is_open && popup.origin == origin)
	{
		close_popup();
		return;
	}
	bool turns = popup.origin == origin && popup.surface.is_visible(); // Clicked again while it was closing (V3)
	popup.kind = kind;
	popup.on = data::NO_DAY;
	popup.occurrence_start = 0;
	load_popup(key);
	if (kind == EVENT && !popup.is_new && popup.entry.repeat.len > 0)
	{
		long occ_start;
		long occ_end;
		if (find_occurrence(key, part_value, &occ_start, &occ_end))
		{
			popup.on = dates::day_in(occ_start);
			popup.occurrence_start = occ_start;
			popup.entry.start = occ_start;
			popup.entry.end = occ_end;
			form::fill(&app.fields, &popup.entry);
		}
	}
	popup.origin = origin;
	if (!turns)
	{
		popup.surface = {};
		popup.surface.x.set(0);
		popup.surface.y.set(0);
		Part* part = app.parts.find(origin);
		popup.surface.has_origin = part != null;
		if (part) popup.surface.origin = part.visible;
	}
	popup.surface.open();
	if (kind == SETTINGS)
	{
		app.start_with_windows = win::starts_with_windows();
		data::set_text(&app.import_note, "");
		app.focus = ui::id_of(OPEN_FOLDER);
	}
	else
	{
		app.focus = ui::id_of(FIELD, Field.TITLE.ordinal);
		app.fields[Field.TITLE.ordinal].select_all();
	}
}

fn void new_event(ulong origin, long start, int minutes, bool all_day)
{
	if (app.popup.surface.is_open && !leave_popup()) return;
	// It is in the view at once, and without another origin the popup grows out of it
	open_popup(EVENT, origin == 0 || all_day ? ui::id_of(EVENT, 0, "") : origin, "");
	Entry* e = &app.popup.entry;
	e.start = start;
	e.end = all_day ? start + dates::DAY_MINUTES : start + minutes;
	e.all_day = all_day;
	data::set_text(&e.calendar, first_calendar());
	form::fill(&app.fields, e);
	app.popup.surface.has_origin = true;
}

fn String first_calendar()
{
	if (app.is_open) foreach (&c : app.store.entries[Kind.CALENDAR.ordinal]) if (!app.settings.is_hidden(c.id)) return c.id;
	return "";
}

fn void close_popup()
{
	if (!app.popup.surface.is_open) return;
	app.popup.surface.close();
	app.focus = app.popup.is_new && app.popup.kind == EVENT ? 0 : app.popup.origin; // The focus returns to where it was (W3)
}

fn bool save_popup() // Whether it is closed now
{
	Popup* popup = &app.popup;
	if (popup.kind == SETTINGS)
	{
		close_popup();
		return true;
	}
	Problem problem = form::read(&app.fields, &popup.entry, app.today);
	popup.problem = problem.text;
	app.is_dirty = true;
	if (problem.text.len > 0)
	{
		set_focus(ui::id_of(FIELD, problem.field.ordinal));
		return false;
	}
	Entry* old = app.is_open ? app.store.find(popup.entry.kind, popup.entry.id) : null;
	if (old && popup.entry.kind == EVENT && old.repeat.len > 0 && popup.on != data::NO_DAY)
	{
		Entry as_all = popup.entry.copy();
		long delta = popup.entry.start - popup.occurrence_start;
		as_all.start = old.start + delta;
		as_all.end = as_all.start + (popup.entry.end - popup.entry.start);
		bool is_same = old.has_same_content(&as_all);
		as_all.free();
		if (is_same)
		{
			close_popup();
			return true;
		}
		ask_scope(ui::id_of(SAVE), popup.entry.copy(), popup.on, popup.occurrence_start, true);
		return false;
	}
	bool is_same = old && old.has_same_content(&popup.entry);
	if (!is_same && !put(popup.entry.copy()))
	{
		popup.problem = "Not saved: the file cannot be written.";
		return false;
	}
	close_popup();
	return true;
}

fn bool leave_popup() // After a click elsewhere
{
	bool is_empty = app.popup.is_new && app.fields[Field.TITLE.ordinal].str().trim().len == 0;
	if (!is_empty) return save_popup();
	close_popup();
	return true;
}

// ---- Questions

fn void ask(QuestionKind kind, ulong origin)
{
	Question* question = &app.question;
	if (question.surface.is_open || (kind == CONFLICT && app.store.conflicts.len() == 0)) return;
	question.pending.free();
	question.kind = kind;
	question.back = app.focus;
	question.origin = origin;
	question.of = app.popup.entry.kind;
	question.on = kind == REMOVE ? app.popup.on : data::NO_DAY;
	question.old_start = 0;
	question.closes_popup = false;
	data::set_text(&question.id, app.popup.entry.id);
	question.surface = {};
	question.surface.x.set(0);
	question.surface.y.set(0);
	Part* part = app.parts.find(origin);
	question.surface.has_origin = part != null;
	if (part) question.surface.origin = part.visible;
	question.surface.open();
	app.focus = ui::id_of(kind == REMOVE ? Action.NO : Action.KEEP, 0);
}

fn void ask_scope(ulong origin, Entry pending, int on, long old_start, bool closes_popup)
{
	Question* question = &app.question;
	if (question.surface.is_open)
	{
		pending.free();
		return;
	}
	question.pending.free();
	question.kind = SCOPE;
	question.back = app.focus;
	question.origin = origin;
	question.of = EVENT;
	data::set_text(&question.id, pending.id);
	question.on = on;
	question.old_start = old_start;
	question.pending = pending;
	question.closes_popup = closes_popup;
	question.surface = {};
	question.surface.x.set(0);
	question.surface.y.set(0);
	Part* part = app.parts.find(origin);
	question.surface.has_origin = part != null;
	if (part) question.surface.origin = part.visible;
	question.surface.open();
	app.focus = ui::id_of(Action.YES, 1);
}

fn void close_question()
{
	app.question.pending.free();
	app.question.surface.close();
	app.focus = app.question.back;
	app.is_dirty = true;
}

fn void answer(sz chosen)
{
	if (app.question.kind == CONFLICT)
	{
		if (app.store.conflicts.len() == 0 || chosen >= app.store.conflicts[0].versions.len()) return close_question();
		if (catch app.store.settle(0, chosen)) report("Not saved: the file cannot be written");
		if (app.store.conflicts.len() == 0) close_question();
		return;
	}
	if (app.question.kind == SCOPE)
	{
		Entry pending = app.question.pending;
		app.question.pending = {};
		int on = app.question.on;
		long old_start = app.question.old_start;
		bool closes = app.question.closes_popup;
		String parent_id = app.question.id.tcopy();
		close_question();
		bool ok = true;
		if (chosen == 1)
		{
			if (catch app.store.put_occurrence(pending, parent_id, on))
			{
				report("Not saved: the file cannot be written");
				(void)app.store.reload();
				ok = false;
			}
			else
			{
				report("");
			}
		}
		else
		{
			Entry* old = app.is_open ? app.store.find(EVENT, parent_id) : null;
			if (old)
			{
				long delta = pending.start - old_start;
				long duration = pending.end - pending.start;
				pending.start = old.start + delta;
				pending.end = pending.start + duration;
				ok = put(pending);
			}
			else
			{
				pending.free();
			}
		}
		app.is_dirty = true;
		if (ok && closes) close_popup();
		return;
	}
	int on = app.question.on;
	close_question();
	Entry* e = app.is_open ? app.store.find(app.question.of, app.question.id) : null;
	if (!e) return;
	if (e.kind == TODO) add_ghost_removed(e);
	ulong neighbor = app.parts.neighbor(app.popup.origin);
	if (chosen == 1 && e.kind == EVENT && e.repeat.len > 0 && on != data::NO_DAY)
	{
		if (catch app.store.skip_occurrence(e.id, on))
		{
			report("Not saved: the file cannot be written");
			return;
		}
	}
	else if (catch app.store.remove(app.question.of, app.question.id))
	{
		report("Not saved: the file cannot be written");
		return;
	}
	close_popup();
	app.focus = neighbor; // So the keyboard goes on from there (W3)
}

fn void add_ghost_removed(Entry* e)
{
	sz before = app.ghosts.len();
	add_ghost(e);
	if (app.ghosts.len() > before) app.ghosts.get_ref(before).is_done = false;
}

// ---- Drawing them

fn void draw_popup()
{
	Popup* popup = &app.popup;
	if (!popup.surface.is_visible()) return;
	Part* part = app.parts.find(popup.origin);
	if (part && part.visible.width > 0) popup.surface.origin = part.visible;
	float width = popup.kind == CALENDAR ? 280 : POPUP_WIDTH;
	tick(&popup.surface.height, 1);
	if (popup.surface.is_open) popup.surface.put(width, popup.surface.height.value > 0 ? popup.surface.height.value : 400);
	if (popup.surface.is_open) app.parts.top = app.parts.all.len();
	bool was_picture = app.is_picture;
	app.is_picture = !popup.surface.is_open;
	popup.surface.begin(8);
	block(popup.surface.box);

	float y = popup.kind == SETTINGS ? draw_settings(width) : draw_form(width);
	fit(&popup.surface.height, y);
	popup.surface.end();
	app.is_picture = was_picture;
}

fn void fit(Spring* height, float to)
{
	if (height.target == to) return;
	if (height.value == 0)
	{
		height.set(to);
	}
	else
	{
		height.aim(to, look::seconds_for(to - height.value, app.look.is_animated));
	}
	app.is_moving = true;
}

fn void block(Box box) // Clicks do not reach what is below
{
	add_part({ .action = NOTHING, .role = BUTTON, .box = box.moved(-app.offset_x, -app.offset_y) }, "");
}

fn float draw_form(float width)
{
	Popup* popup = &app.popup;
	Entry* e = &popup.entry;
	float inner = width - 12;
	float y = 6;
	draw_field(TITLE, { 6, y, inner, FIELD_HEIGHT }, popup.kind == CALENDAR ? "Name" : "Title");
	y += FIELD_HEIGHT + 8;
	switch (popup.kind)
	{
		case EVENT:
			foreach (i, name : (String[]) { "Starts", "Ends" })
			{
				label(name, { 14, y, 56, FIELD_HEIGHT });
				draw_field(i == 0 ? START_DAY : END_DAY, { 72, y, 104, FIELD_HEIGHT }, i == 0 ? "First day" : "Last day");
				if (!e.all_day) draw_field(i == 0 ? START_TIME : END_TIME, { 180, y, 64, FIELD_HEIGHT }, i == 0 ? "Start time" : "End time");
				if (i == 0) draw_check(ALL_DAY, "", { 252, y, width - 258, FIELD_HEIGHT }, "All day", e.all_day, app.look.palette.accent);
				y += FIELD_HEIGHT + 4;
			}
			y += 4;
			if (app.is_open && app.store.entries[Kind.CALENDAR.ordinal].len() > 0)
			{
				y = heading("Calendar", y);
				float x = 6;
				foreach (&c : app.store.entries[Kind.CALENDAR.ordinal])
				{
					y = chip(&x, y, width, { .action = SET_CALENDAR, .key = c.id, .is_on = e.calendar == c.id }, c.title);
				}
				y += 28 + 8;
			}
			y = heading("Repeats", y);
			float x = 6;
			foreach (i, name : REPEAT_NAMES) y = chip(&x, y, width, { .action = SET_REPEAT, .value = i, .is_on = e.repeat == REPEATS[i] }, name);
			y += 28 + 4;
			if (e.repeat.len > 0)
			{
				label("Until", { 14, y, 56, FIELD_HEIGHT });
				draw_field(UNTIL, { 72, y, 104, FIELD_HEIGHT }, "Last day to repeat, or empty");
				y += FIELD_HEIGHT + 4;
			}
			y += 4;
			y = heading("Reminder", y);
			x = 6;
			bool is_other = e.remind != data::NO_REMINDER;
			foreach (i, name : REMIND_NAMES)
			{
				if (e.remind == REMINDS[i]) is_other = false;
				y = chip(&x, y, width, { .action = SET_REMIND, .value = REMINDS[i], .is_on = e.remind == REMINDS[i] }, name);
			}
			if (is_other) y = chip(&x, y, width, { .action = SET_REMIND, .value = e.remind, .is_on = true }, string::tformat("%d min", e.remind));
			y += 28 + 8;
			draw_field(PLACE, { 6, y, inner, FIELD_HEIGHT }, "Place");
			y += FIELD_HEIGHT + 4;
			draw_field(NOTES, { 6, y, inner, 72 }, "Notes");
			y += 72 + 8;
		case TODO:
			label("Due", { 14, y, 56, FIELD_HEIGHT });
			draw_field(DUE, { 72, y, 104, FIELD_HEIGHT }, "Due day, or empty");
			y += FIELD_HEIGHT + 8;
			draw_field(NOTES, { 6, y, inner, 72 }, "Notes");
			y += 72 + 8;
		case CALENDAR:
			foreach (i, tint : look::Tint::values)
			{
				Box b = { 6 + (float)i * 33, y, 31, 32 };
				bool is_on = e.color == tint.name;
				ulong id = add_part({ .action = SET_COLOR, .value = i, .role = RADIO, .box = b, .is_on = is_on, .takes_focus = true }, tint.name);
				plate(id, b, 6, ROW, false);
				Shades s = look::shades_of(tint, &app.look.palette);
				// In a contrast theme all are alike, so the name says it
				if (app.look.palette.is_contrast)
				{
					render::text(tint.name[:2], b, app.look.palette.text, { .is_centered = true });
				}
				else
				{
					render::fill(b.inset(8, 8.5f), s.edge, 8);
				}
				if (is_on) render::outline(b.inset(3, 3.5f), app.look.palette.text, 13, 2);
			}
			y += 32 + 8;
		default: break;
	}
	if (popup.problem.len > 0)
	{
		Box b = { 6, y, inner, 28 };
		message(b, popup.problem, app.look.palette.negative);
		y += 28 + 8;
	}
	if (!popup.is_new) button(DELETE, { 6, y, 76, FIELD_HEIGHT }, "Delete", BUTTON);
	button(CANCEL, { width - 6 - 76 - 8 - 76, y, 76, FIELD_HEIGHT }, "Cancel", BUTTON);
	button(SAVE, { width - 6 - 76, y, 76, FIELD_HEIGHT }, "Save", MAIN);
	return y + FIELD_HEIGHT + 6;
}

fn float draw_settings(float width)
{
	Palette* p = &app.look.palette;
	float y = heading("Your files", 8);
	float height = wrapped(app.settings.folder, { 14, y, width - 28, 60 }, p.text);
	y += height + 8;
	button(OPEN_FOLDER, { 6, y, 128, FIELD_HEIGHT }, "Open the folder", BUTTON);
	button(CHOOSE_FOLDER, { 142, y, 128, FIELD_HEIGHT }, "Choose another", BUTTON);
	y += FIELD_HEIGHT + 8;
	button(IMPORT_ICS, { 6, y, 128, FIELD_HEIGHT }, "Import .ics", BUTTON);
	y += FIELD_HEIGHT + 6;
	if (app.import_note.len > 0) y += wrapped(app.import_note, { 14, y, width - 28, 80 }, p.text) + 6;
	y += 6;
	y = heading("Reminders", y);
	draw_check(START_WITH_WINDOWS, "", { 6, y, width - 12, FIELD_HEIGHT }, "Start with Windows", app.start_with_windows, p.accent);
	y += FIELD_HEIGHT + 4;
	y += wrapped("Closing the window keeps Almanac in the notification area so reminders still appear.", { 14, y, width - 28, 60 }, p.muted) + 12;
	y = heading("Sync", y);
	String text = string::tformat("Everything is plain text, one line for each entry, so git can carry it to other PCs and to a phone. Changes on this PC are counted for “%s”.", app.settings.pc);
	y += wrapped(text, { 14, y, width - 28, 90 }, p.muted) + 12;
	button(CANCEL, { width - 6 - 76, y, 76, FIELD_HEIGHT }, "Close", BUTTON);
	return y + FIELD_HEIGHT + 6;
}

fn void draw_question()
{
	Question* question = &app.question;
	if (!question.surface.is_visible()) return;
	Part* part = app.parts.find(question.origin);
	if (part && part.visible.width > 0) question.surface.origin = part.visible;
	float width = question.kind == CONFLICT ? 420 : 340;
	tick(&question.surface.height, 1);
	if (question.surface.is_open)
	{
		question.surface.put(width, question.surface.height.value > 0 ? question.surface.height.value : 160);
		app.parts.top = app.parts.all.len();
		block({ 0, 0, app.width, app.height });
	}
	bool was_picture = app.is_picture;
	app.is_picture = !question.surface.is_open;
	question.surface.begin(8);
	float y = question.kind == REMOVE ? draw_remove(width) : question.kind == SCOPE ? draw_scope(width) : draw_conflict(width);
	if (y > 0) fit(&question.surface.height, y);
	question.surface.end();
	app.is_picture = was_picture;
}

fn float draw_remove(float width)
{
	Palette* p = &app.look.palette;
	Entry* e = app.is_open ? app.store.find(app.question.of, app.question.id) : null;
	if (!e) return 0;
	float y = 14;
	y += wrapped(string::tformat("Delete “%s”?", e.title), { 14, y, width - 28, 60 }, p.text, { .size = 14, .is_strong = true }) + 6;
	bool is_repeating = e.kind == EVENT && e.repeat.len > 0 && app.question.on != data::NO_DAY;
	String detail = e.kind == CALENDAR ? "Its events stay, without a calendar." : is_repeating
		? "This event repeats." : e.kind == EVENT && e.repeat.len > 0
		? "All its repetitions go, too." : "If the folder is in git, its history still has it.";
	y += wrapped(detail, { 14, y, width - 28, 60 }, p.muted) + 14;
	if (is_repeating)
	{
		button(YES, { width - 6 - 76 - 8 - 64 - 8 - 116, y, 116, FIELD_HEIGHT }, "Only this one", BUTTON, 1);
		button(YES, { width - 6 - 76 - 8 - 64, y, 64, FIELD_HEIGHT }, "All", BUTTON, 0);
		button(NO, { width - 6 - 76, y, 76, FIELD_HEIGHT }, "Keep", MAIN);
	}
	else
	{
		button(YES, { width - 6 - 76 - 8 - 76, y, 76, FIELD_HEIGHT }, "Delete", BUTTON);
		button(NO, { width - 6 - 76, y, 76, FIELD_HEIGHT }, "Keep", MAIN);
	}
	return y + FIELD_HEIGHT + 6;
}

fn float draw_scope(float width)
{
	Palette* p = &app.look.palette;
	float y = 14;
	y += wrapped(string::tformat("Change “%s”?", app.question.pending.title), { 14, y, width - 28, 60 }, p.text, { .size = 14, .is_strong = true }) + 6;
	y += wrapped("This event repeats.", { 14, y, width - 28, 60 }, p.muted) + 14;
	button(YES, { width - 6 - 76 - 8 - 64 - 8 - 116, y, 116, FIELD_HEIGHT }, "Only this one", MAIN, 1);
	button(YES, { width - 6 - 76 - 8 - 64, y, 64, FIELD_HEIGHT }, "All", BUTTON, 0);
	button(NO, { width - 6 - 76, y, 76, FIELD_HEIGHT }, "Cancel", BUTTON);
	return y + FIELD_HEIGHT + 6;
}

fn float draw_conflict(float width)
{
	Palette* p = &app.look.palette;
	if (!app.is_open || app.store.conflicts.len() == 0) return 0;
	Conflict* conflict = &app.store.conflicts[0];
	float y = 14;
	sz count = app.store.conflicts.len();
	String title = count == 1 ? "Which one do you want to keep?" : string::tformat("Which one do you want to keep? (1 of %d)", count);
	y += wrapped(title, { 14, y, width - 28, 40 }, p.text, { .size = 14, .is_strong = true }) + 4;
	y += wrapped("It was changed in two places at the same time.", { 14, y, width - 28, 40 }, p.muted) + 10;
	foreach (i, &e : conflict.versions)
	{
		if (i == 4) break;
		Box card = { 6, y, width - 12, 74 };
		render::fill(card, p.well, 8);
		render::outline(card, p.hairline, 8, hair());
		float right = width - 12 - 100;
		if (e.deleted != data::NO_DAY)
		{
			render::text("Deleted", { 14, y + 8, right, 20 }, p.text, { .is_strong = true });
		}
		else
		{
			String when = e.kind == EVENT ? string::tformat("%s, %s", form::short_day(dates::day_in(e.start)), form::span_text(e.start, e.end, e.all_day))
				: e.kind == TODO ? (e.done != data::NO_DAY ? "Done" : e.due != data::NO_DAY ? string::tformat("Due %s", form::short_day(e.due)) : "Not done")
				: e.color;
			if (e.place.len > 0) when = string::tformat("%s · %s", when, e.place);
			if (e.notes.len > 0) when = string::tformat("%s · %s", when, e.notes.treplace("\n", " "));
			render::text(e.title, { 14, y + 8, right, 20 }, p.text, { .is_strong = true });
			render::text(when, { 14, y + 28, right, 18 }, p.text);
		}
		render::text(string::tformat("Changed by %s", who_changed(&conflict.versions, i)), { 14, y + 48, right, 18 }, p.muted, { .size = 12 });
		button(KEEP, { width - 12 - 88, y + 21, 88, FIELD_HEIGHT }, "Keep this", BUTTON, i,
			string::tformat("Keep this: %s, changed by %s", e.deleted != data::NO_DAY ? "deleted" : e.title, who_changed(&conflict.versions, i)));
		y += 74 + 4;
	}
	y += 8;
	button(NO, { width - 6 - 96, y, 96, FIELD_HEIGHT }, "Not now", BUTTON);
	return y + FIELD_HEIGHT + 6;
}

fn String who_changed(Entries* versions, sz which) // Whoever counted further than in another version. Temporary
{
	DString names;
	names.tinit();
	foreach (count : versions.get_ref(which).v)
	{
		foreach (i, &other : *versions)
		{
			if (i == which || other.changes_of(count.pc) >= count.changes) continue;
			if (names.len() > 0) names.append_string(", ");
			names.append_string(count.pc == data::BY_HAND ? "hand" : count.pc);
			break;
		}
	}
	return names.len() > 0 ? names.str_view() : "another PC";
}

// ---- Tooltips: the name of an icon, after a moment

const double TIP_AFTER = 0.6;

fn void draw_tip()
{
	Part* part = app.parts.find(app.hovered);
	bool wants = part && part.has_tip && app.pressed == 0 && app.drag.kind == NONE;
	if (wants && tip.id != part.id)
	{
		tip.id = part.id;
		tip.since = app.time;
	}
	if (!wants) tip.id = 0;
	bool is_due = wants && app.time - tip.since >= TIP_AFTER;
	if (is_due && !tip.surface.is_open)
	{
		tip.surface.has_origin = true;
		tip.surface.origin = part.visible;
		data::set_text(&tip.text, part.name());
		tip.surface.open();
	}
	if (!is_due && tip.surface.is_open) tip.surface.close();
	if (wants && !is_due) app.wake_at = tip.since + TIP_AFTER;
	if (!tip.surface.is_visible()) return;
	Point size = render::text_size(tip.text, { .size = 12 });
	if (tip.surface.is_open)
	{
		tip.surface.put(math::ceil(size.x) + 16, 26);
		Box* box = &tip.surface.box; // Below, in the middle
		Box o = tip.surface.origin;
		box.x = render::snap(math::clamp(o.x + (o.width - box.width) / 2, 4.0f, math::max(4.0f, app.width - box.width - 4)));
		box.y = o.bottom() + 6 + 26 < app.height ? o.bottom() + 6 : o.y - 6 - 26;
	}
	tip.surface.begin(4);
	render::text(tip.text, { 8, 0, math::ceil(size.x) + 2, 26 }, app.look.palette.text, { .size = 12 });
	tip.surface.end();
}
