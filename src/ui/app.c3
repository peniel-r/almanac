// What the window shows and what the user does with it. frame() draws everything and lists its parts; the functions named
// on_... get what the user does. Nothing here waits.
module almanac::app;
import almanac::data, almanac::dates, almanac::edit, almanac::form, almanac::look, almanac::render, almanac::settings;
import almanac::ui, almanac::win, std::collections::list, std::io, std::math;

enum View : (String title, String name)
{
	DAY    { "Day", "day" },
	WEEK   { "Week", "week" },
	MONTH  { "Month", "month" },
	AGENDA { "Agenda", "agenda" },
}

struct App
{
	win::Window window;
	Store store;
	Settings settings;
	win::Look look;
	bool is_open;        // The store could be read
	bool in_settings;    // Full-window Settings page is shown
	bool start_with_windows;
	String import_note;  // Result of the last .ics import. Owned
	String pc_note;      // Result of saving the PC name. Owned
	String trouble;      // What went wrong with the files. Owned
	float width;
	float height;

	View view;
	int day;             // The one that was chosen; the view shows what is around it
	int today;
	long now;
	Slide slide;
	Spring tab_x;
	Spring tab_width;

	Parts parts;
	ulong focus;
	bool shows_focus;    // Only while the keyboard is in use (W3)
	ulong hovered;
	ulong pressed;
	float mouse_x;
	float mouse_y;
	Light[24] lights;

	Spring grid_scroll;  // Of the hours
	Spring list_scroll;  // Of the agenda
	Spring todo_scroll;
	Spring settings_scroll;
	float grid_most;     // How far they go
	float list_most;
	float todo_most;
	float settings_most;
	Spring* scroll_now;  // For the parts that are being added
	Box clip;
	float offset_x;      // Of the surface that is being drawn
	float offset_y;
	bool is_picture;     // Drawn only to be seen, such as the view that leaves

	List{Place} places;
	bool must_jump;      // Things are at their new places at once, such as after a change of the size
	Drag drag;
	List{Ghost} ghosts;
	bool shows_done;

	Popup popup;
	Question question;
	Edit[form::FIELDS] fields;
	float[form::FIELDS] field_scroll;
	Box[form::FIELDS] field_boxes; // Of the text in them, for the mouse
	bool is_selecting;

	double time;
	float dt;
	double wake_at;      // When another frame is needed at the latest. 0: never
	Box caret;
	Box grid;            // The days, without what is scrolled away
	float grid_top;      // Where midnight is
	int grid_first;
	int grid_days;
	Box cells;           // Of the month
	int cells_first;
	bool is_moving;      // Another frame is needed
	bool is_dirty;       // Something has changed
	ulong frames;
}

struct Slide // One view replaces another (V7)
{
	Spring way; // 0 to 1
	View view;  // The one that leaves
	int day;
	float direction;
	bool is_on;
}

struct Light // Fades of hover and press
{
	ulong id;
	float hover;
	float press;
}

struct Place // Where something is on its way to
{
	ulong id;
	Spring x;
	Spring y;
	Spring width;
	Spring height;
	ulong frame;
}

struct Ghost // What has just left the list of to-dos (V9)
{
	String title; // Owned
	bool is_done;
	float y;
	float age;
	bool is_known;  // Its place in the list was found
	ulong id;
}

enum DragKind { NONE, WAITING, MOVE, RESIZE, CREATE, TODO, SLIDER }

struct Drag
{
	DragKind kind;
	DragKind then;    // What it becomes once the mouse has moved
	String id;        // Of the entry. Owned
	int number;       // Which of its occurrences
	int days;         // How many days after its start the part is that was taken
	Box box;          // Where it was
	float from_x;
	float from_y;
	long old_start;
	long old_end;
	long start;
	long end;
	bool has_target;
}

App app;

// ---- Beginning and end

fn void start()
{
	Settings* s = &app.settings;
	app.look = win::look_now(s.theme, s.accent, s.animation, s.transparency, s.backdrop, s.opacity, s.text_color);
	app.parts.all.init(mem);
	app.places.init(mem);
	app.ghosts.init(mem);
	app.popup.entry = data::new_entry(EVENT, "");
	app.fields[Field.ADD.ordinal].init("");
	app.now = win::now();
	app.today = app.day = dates::day_in(app.now);
	app.view = WEEK;
	foreach (view : View::values) if (view.name == app.settings.view) app.view = view;
	app.grid_scroll.set(7.5f * HOUR);
	app.must_jump = true;
	open_store();
}

fn void open_store()
{
	if (app.is_open) app.store.close();
	app.is_open = false;
	if (catch err = app.store.open(app.settings.folder, app.settings.pc, app.today))
	{
		report("The folder cannot be used");
		return;
	}
	app.is_open = true;
	report("");
}

fn void stop()
{
	close_drag();
	if (app.is_open) app.store.close();
	foreach (&field : app.fields) field.free();
	foreach (&ghost : app.ghosts) ghost.title.free(mem);
	app.ghosts.free();
	app.places.free();
	app.parts.all.free();
	app.popup.entry.free();
	app.question.pending.free();
	data::set_text(&app.question.id, "");
	data::set_text(&app.import_note, "");
	data::set_text(&app.pc_note, "");
	data::set_text(&app.trouble, "");
	data::set_text(&tip.text, "");
	Settings settings = app.settings;
	app = {};
	app.settings = settings; // Freed by main, which saves them last
}

fn Settings* settings_of() => &app.settings;

fn void report(String text)
{
	data::set_text(&app.trouble, text);
	app.is_dirty = true;
}

fn void on_files_changed() // By git, an editor, or by ourselves
{
	if (!app.is_open || !app.store.is_outdated()) return;
	if (catch app.store.reload())
	{
		report("The files cannot be read");
	}
	else
	{
		report("");
	}
}

fn bool on_look_changed() // Whether it has really changed. Some programs announce other settings whenever a window gets the focus
{
	Settings* s = &app.settings;
	Look look = win::look_now(s.theme, s.accent, s.animation, s.transparency, s.backdrop, s.opacity, s.text_color);
	if (look.is_same(&app.look)) return false;
	app.look = look;
	app.is_dirty = true;
	return true;
}

fn void apply_look()
{
	if (on_look_changed() && app.window) win::set_backdrop(app.window, &app.look);
}

fn void on_minute()
{
	long now = win::now();
	if (now == app.now) return;
	int today = dates::day_in(now);
	if (app.day == app.today && today != app.today) app.day = today;
	app.now = now;
	app.today = today;
	if (app.is_open) app.store.today = today;
	app.is_dirty = true;
}

// Saving. A popup stays open if it fails, so nothing that was typed is lost
fn bool put(Entry e) // Takes it over
{
	if (!app.is_open)
	{
		e.free();
		return false;
	}
	app.is_dirty = true;
	if (catch app.store.put(e))
	{
		report("Not saved: the file cannot be written");
		(void)app.store.reload();
		return false;
	}
	report("");
	return true;
}

// ---- Going to another day or view

fn void show(View view, int day)
{
	if (view == app.view && day == app.day) return;
	bool is_same = view == app.view && first_day(view, day) == first_day(view, app.day) && view != AGENDA;
	if (!is_same)
	{
		// A closer look comes from the right, as does what is later
		float direction = view == app.view ? (day > app.day ? 1.0f : -1.0f) : (view.ordinal < app.view.ordinal ? 1.0f : -1.0f);
		if (view == AGENDA || app.view == AGENDA) direction = view == AGENDA ? 1 : -1;
		app.slide.view = app.view;
		app.slide.day = app.day;
		app.slide.direction = direction;
		app.slide.is_on = app.look.is_animated;
		app.slide.way.set(0);
		app.slide.way.aim(1, look::seconds_for(72, app.look.is_animated));
		app.must_jump = true;
		if (view == AGENDA) app.list_scroll.set(0);
	}
	app.view = view;
	app.day = day;
	if (app.settings.view != view.name) data::set_text(&app.settings.view, view.name);
	app.is_dirty = true;
}

fn int first_day(View view, int day)
{
	switch (view)
	{
		case WEEK: return dates::week_start(day);
		case MONTH: return dates::month_start(day);
		default: return day;
	}
}

fn void go(int direction)
{
	switch (app.view)
	{
		case DAY: show(DAY, app.day + direction);
		case WEEK: show(WEEK, app.day + 7 * direction);
		case MONTH: show(MONTH, dates::add_months(app.day, direction));
		case AGENDA: show(AGENDA, app.day + 7 * direction);
	}
}

// ---- What a part does

fn void act(Part* part, bool by_mouse)
{
	app.is_dirty = true;
	Part p = *part; // The list is made anew while this runs
	String key = p.key.tcopy();
	switch (p.action)
	{
		case PREVIOUS:
			if (app.in_settings) close_settings();
			go(-1);
		case NEXT:
			if (app.in_settings) close_settings();
			go(1);
		case TODAY:
			if (app.in_settings) close_settings();
			show(app.view, app.today);
		case SHOW_VIEW:
			if (app.in_settings) close_settings();
			show((View)p.value, app.day);
		case DAY: show(p.key == "mini" ? app.view : View.DAY, (int)p.value);
		case NEW_EVENT:
			if (app.in_settings) close_settings();
			new_event(p.id, default_start(), 60, false);
		case SETTINGS:
			if (app.in_settings) { close_settings(); } else { open_settings(); }
		case CLOSE_SETTINGS: close_settings();
		case SAVE_PC: save_pc_name();
		case SET_DEFAULT_VIEW:
			app.view = (View)p.value;
			if (app.settings.view != app.view.name) data::set_text(&app.settings.view, app.view.name);
		case SET_THEME:
			data::set_text(&app.settings.theme, key);
			apply_look();
		case SET_ACCENT:
			data::set_text(&app.settings.accent, key);
			apply_look();
		case SET_BACKDROP:
			data::set_text(&app.settings.backdrop, key);
			apply_look();
		case SET_OPACITY:
			break; // Handled directly by dragging/clicking the slider or Left/Right keys
		case SET_TEXT_COLOR:
			data::set_text(&app.settings.text_color, key);
			apply_look();
		case SET_ANIMATION:
			String[3] modes = { "", "on", "off" };
			data::set_text(&app.settings.animation, modes[(sz)p.value]);
			apply_look();
		case SET_TRANSPARENCY:
			String[3] modes = { "", "on", "off" };
			data::set_text(&app.settings.transparency, modes[(sz)p.value]);
			apply_look();
		case TOGGLE_HOLIDAYS_US: app.settings.holidays_us = !app.settings.holidays_us;
		case TOGGLE_HOLIDAYS_MX: app.settings.holidays_mx = !app.settings.holidays_mx;
		case CALENDAR:
			app.settings.toggle(key);
		case EDIT_CALENDAR: open_popup(CALENDAR, p.id, key);
		case NEW_CALENDAR: open_popup(CALENDAR, p.id, "");
		case CONFLICTS: ask(CONFLICT, p.id);
		case UNREADABLE:
			if (app.is_open && !app.store.conflicts.len()) win::open_in_explorer(app.settings.folder);
		case EVENT:
			if (!key.starts_with("holiday:")) open_popup(EVENT, p.id, key, p.value);
		case TODO: open_popup(TODO, p.id, key);
		case CELL: new_event(p.id, dates::moment_of((int)p.value, 0), 0, true);
		case FINISH: finish(key);
		case SHOW_DONE: app.shows_done = !app.shows_done;
		case ALL_DAY: app.popup.entry.all_day = !app.popup.entry.all_day;
		case SET_CALENDAR: data::set_text(&app.popup.entry.calendar, key);
		case SET_REPEAT: data::set_text(&app.popup.entry.repeat, REPEATS[(sz)p.value]);
		case SET_REMIND: app.popup.entry.remind = (int)p.value;
		case SET_COLOR: data::set_text(&app.popup.entry.color, look::Tint::values[(sz)p.value].name);
		case SAVE: save_popup();
		case CANCEL: close_popup();
		case DELETE: ask(REMOVE, p.id);
		case OPEN_FOLDER: win::open_in_explorer(app.settings.folder);
		case CHOOSE_FOLDER: choose_folder();
		case START_WITH_WINDOWS: toggle_start_with_windows();
		case IMPORT_ICS: import_ics_file();
		case YES: answer((sz)p.value);
		case KEEP: answer((sz)p.value);
		case NO: close_question();
		default: break;
	}
}

fn void open_settings()
{
	if (app.popup.surface.is_open && !leave_popup()) return;
	if (app.question.surface.is_open) close_question();
	app.start_with_windows = win::starts_with_windows();
	data::set_text(&app.import_note, "");
	data::set_text(&app.pc_note, "");
	app.fields[Field.PC_NAME.ordinal].init(app.settings.pc);
	app.settings_scroll.set(0);
	app.in_settings = true;
	app.focus = ui::id_of(CLOSE_SETTINGS);
	app.is_dirty = true;
}

fn void close_settings()
{
	if (!app.in_settings) return;
	app.in_settings = false;
	app.focus = ui::id_of(SETTINGS);
	app.is_dirty = true;
}

fn void save_pc_name() => @pool()
{
	String name = app.fields[Field.PC_NAME.ordinal].str().trim().to_lower_tcopy();
	if (name.len == 0)
	{
		data::set_text(&app.pc_note, "Enter a name for this PC.");
		return;
	}
	if (name == data::BY_HAND)
	{
		data::set_text(&app.pc_note, "“hand” is reserved for manual edits.");
		return;
	}
	data::set_text(&app.settings.pc, name);
	if (app.is_open) data::set_text(&app.store.pc, name);
	app.fields[Field.PC_NAME.ordinal].init(name);
	data::set_text(&app.pc_note, "Saved");
}

fn void choose_folder()
{
	String? folder = win::choose_folder(app.window);
	if (catch folder) return;
	data::set_text(&app.settings.folder, folder);
	close_popup();
	open_store();
	win::folder_changed = true;
}

fn void toggle_start_with_windows()
{
	bool next = !app.start_with_windows;
	if (win::set_start_with_windows(next))
	{
		app.start_with_windows = next;
	}
	else
	{
		report("Could not change Start with Windows");
	}
}

fn void import_ics_file() => @pool()
{
	if (!app.is_open) return;
	String? path = win::choose_ics_file(app.window);
	if (catch path) return;
	char[]? bytes = file::load_temp(path);
	if (catch bytes)
	{
		data::set_text(&app.import_note, "The file could not be read.");
		return;
	}
	data::ImportReport? res = data::import_ics(&app.store, (String)bytes, first_calendar());
	if (catch res)
	{
		data::set_text(&app.import_note, "Import failed: the calendar file could not be saved.");
		return;
	}
	data::set_text(&app.import_note, res.summary());
	app.is_dirty = true;
}

fn long default_start() // The next full hour, on the day that is shown
{
	int minute = (dates::minute_in(app.now) / 60 + 1) * 60;
	return dates::moment_of(app.day, app.day == app.today && minute < 23 * 60 ? minute : 9 * 60);
}

fn void finish(String id)
{
	if (!app.is_open) return;
	Entry* e = app.store.find(TODO, id);
	if (!e) return;
	bool is_done = e.done == data::NO_DAY;
	if (is_done && !app.shows_done) add_ghost(e);
	Entry changed = e.copy();
	changed.done = is_done ? app.today : data::NO_DAY;
	put(changed);
}

fn void add_ghost(Entry* e)
{
	if (!app.look.is_animated) return;
	Place* place = find_place(ui::id_of(TODO, 0, e.id));
	if (!place) return;
	app.ghosts.push({ .title = e.title.copy(mem), .is_done = e.deleted == data::NO_DAY, .y = place.y.value, .is_known = true, .id = place.id });
}

fn void add_todo()
{
	Edit* edit = &app.fields[Field.ADD.ordinal];
	String title = edit.str().trim();
	if (title.len == 0) return;
	if (put(data::new_entry(TODO, title))) edit.init("");
	app.is_dirty = true;
}

// ---- Dragging

fn void close_drag()
{
	data::set_text(&app.drag.id, "");
	app.drag = {};
}

fn void begin_drag(Part* part, float x, float y)
{
	close_drag();
	Drag* drag = &app.drag;
	drag.from_x = x;
	drag.from_y = y;
	switch (part.action)
	{
		case EVENT:
			drag.then = part.is_at_edge(y) ? DragKind.RESIZE : DragKind.MOVE;
			if (app.view == AGENDA || part.value >= WHOLE_DAY) return; // Whole days and lists stay where they are
			drag.number = (int)part.value;
		case TODO: drag.then = TODO;
		case GRID: drag.then = CREATE;
		case SET_OPACITY:
			drag.kind = SLIDER;
			drag.box = part.box;
			update_transparency_slider(x, part.box);
			return;
		default: return;
	}
	drag.kind = WAITING;
	drag.box = part.box;
	data::set_text(&drag.id, part.key);
	if (drag.then == MOVE || drag.then == RESIZE)
	{
		Moments moments = moments_of(first_shown(), last_shown());
		defer moments.free();
		foreach (&m : moments)
		{
			if (m.entry.id != drag.id || m.number != drag.number) continue;
			drag.old_start = drag.start = m.start;
			drag.old_end = drag.end = m.end;
		}
		int? day = app.view == MONTH ? cell_at(x, y) : day_at(x);
		if (try day) drag.days = math::max(0, day - dates::day_in(drag.old_start));
	}
}

fn int? day_at(float x) => dates::day_in(moment_at(x, app.grid_top)!);

fn bool is_at_edge() // The pointer shows that the end can be moved
{
	if (app.drag.kind != NONE) return app.drag.kind == RESIZE || (app.drag.kind == WAITING && app.drag.then == RESIZE);
	Part* part = app.parts.at(app.mouse_x, app.mouse_y);
	return part && part.is_at_edge(app.mouse_y);
}

fn void set_transparency_pct(int pct) => @pool()
{
	pct = math::clamp(pct, 0, 100);
	data::set_text(&app.settings.opacity, pct == 0 ? "" : string::tformat("%d", pct));
	apply_look();
}

fn void update_transparency_slider(float x, Box box)
{
	float ratio = math::clamp((x - (box.x + 8)) / math::max(1.0f, box.width - 16), 0.0f, 1.0f);
	set_transparency_pct((int)math::round(ratio * 100.0f));
}

fn void move_drag(float x, float y)
{
	Drag* drag = &app.drag;
	if (drag.kind == NONE) return;
	if (drag.kind == WAITING)
	{
		if (math::abs(x - drag.from_x) < 4 && math::abs(y - drag.from_y) < 4) return;
		drag.kind = drag.then;
		if (drag.kind == CREATE) drag.old_start = moment_at(drag.from_x, drag.from_y - HOUR / 8) ?? 0;
	}
	app.is_dirty = true;
	switch (drag.kind)
	{
		case MOVE:
			// Next to the view it would go back to where it was
			drag.start = drag.old_start;
			drag.end = drag.old_end;
			if (app.view == MONTH)
			{
				int? day = cell_at(x, y);
				if (try day)
				{
					drag.start = dates::moment_of(day - drag.days, dates::minute_in(drag.old_start));
					drag.end = drag.start + (drag.old_end - drag.old_start);
				}
				break;
			}
			// The upper edge decides, not the pointer
			if (!app.grid.has(x, y)) break;
			long? at = moment_at(x, y - (drag.from_y - drag.box.y), drag.days > 0 ? -24 * 60 : 0);
			if (try at)
			{
				drag.start = form::start_of_dragged(drag.old_start, drag.days, at);
				drag.end = drag.start + (drag.old_end - drag.old_start);
			}
		case RESIZE:
			long? at = moment_at(drag.from_x, y, 0, 24 * 60);
			if (try at) drag.end = at > drag.old_start + 15 ? at : drag.old_start + 15;
		case CREATE:
			long? at = moment_at(drag.from_x, y, 0, 24 * 60);
			if (try at)
			{
				drag.start = at < drag.old_start ? at : drag.old_start;
				drag.end = at < drag.old_start ? drag.old_start + 15 : at > drag.start + 15 ? at : drag.start + 15;
			}
		case TODO:
			long? at = moment_at(x, y);
			drag.has_target = @ok(at) && app.grid.has(x, y);
			if (try at)
			{
				drag.start = at;
				drag.end = at + 60;
			}
		case SLIDER:
			update_transparency_slider(x, drag.box);
		default: break;
	}
}

fn void end_drag(bool is_dropped)
{
	Drag drag = app.drag;
	app.drag.id = "";
	app.drag = {};
	defer data::set_text(&drag.id, "");
	app.is_dirty = true;
	if (!is_dropped || !app.is_open) return;
	switch (drag.kind)
	{
		case MOVE:
		case RESIZE:
			Entry* e = app.store.find(EVENT, drag.id);
			if (!e || (drag.start == drag.old_start && drag.end == drag.old_end)) return;
			if (e.repeat.len > 0)
			{
				Entry moved = e.copy();
				moved.start = drag.start;
				moved.end = drag.end;
				ask_scope(0, moved, dates::day_in(drag.old_start), drag.old_start, false);
				return;
			}
			Entry moved = e.copy();
			moved.start += drag.start - drag.old_start;
			moved.end = moved.start + (drag.end - drag.start);
			put(moved);
		case CREATE:
			new_event(0, drag.start, (int)(drag.end - drag.start), false);
		case TODO:
			Entry* e = app.store.find(TODO, drag.id);
			if (!e || !drag.has_target) return;
			Entry event = data::new_entry(EVENT, e.title);
			event.start = drag.start;
			event.end = drag.end;
			data::set_text(&event.calendar, first_calendar());
			put(event);
		default: break;
	}
}

// ---- Mouse and keyboard

fn bool on_mouse_move(float x, float y) // Whether something has to be drawn
{
	app.mouse_x = x;
	app.mouse_y = y;
	if (app.is_selecting)
	{
		Field field;
		if (focused_field(&field)) app.fields[field.ordinal].place(field_position(field, x, y), true);
		return true;
	}
	move_drag(x, y);
	Part* part = app.drag.kind > WAITING ? null : app.parts.at(x, y);
	ulong id = part ? part.id : 0;
	if (id == app.hovered) return app.is_dirty;
	app.hovered = id;
	return true;
}

fn void on_mouse_down(float x, float y, bool is_double)
{
	on_mouse_move(x, y);
	app.is_dirty = true;
	app.shows_focus = false;
	Part* part = app.parts.at(x, y);
	app.pressed = part ? part.id : 0;
	bool is_inside = part && part - app.parts.all.get_ref(0) >= app.parts.top;
	if (app.popup.surface.is_open && !app.question.surface.is_open && !is_inside)
	{
		// A click next to the popup keeps what was typed. On what opened it, it closes it as well
		bool is_origin = part && part.id == app.popup.origin;
		if (!leave_popup() || is_origin) app.pressed = 0;
		if (is_origin) return;
		part = app.parts.find(app.pressed);
	}
	if (!part)
	{
		app.focus = 0;
		return;
	}
	if (part.takes_focus) app.focus = part.id;
	if (part.action == FIELD)
	{
		Field field = (Field)part.value;
		Edit* edit = &app.fields[field.ordinal];
		sz at = field_position(field, x, y);
		if (is_double)
		{
			edit.select_word(at);
		}
		else
		{
			edit.place(at, win::is_down(SHIFT));
			app.is_selecting = true;
		}
		return;
	}
	begin_drag(part, x, y);
}

fn void on_mouse_up(float x, float y)
{
	on_mouse_move(x, y);
	app.is_dirty = true;
	ulong pressed = app.pressed;
	app.pressed = 0;
	app.is_selecting = false;
	if (app.drag.kind > WAITING)
	{
		end_drag(true);
		return;
	}
	float from_y = app.drag.from_y;
	close_drag();
	Part* part = app.parts.at(x, y);
	if (!part || part.id != pressed || part.action == FIELD) return;
	if (part.action == GRID)
	{
		long? at = moment_at(x, from_y - HOUR / 8);
		if (try at) new_event(0, at / 30 * 30, 60, false);
		return;
	}
	act(part, true);
}

fn void on_mouse_leave()
{
	app.hovered = 0;
	app.is_dirty = true;
}

fn void on_wheel(float lines)
{
	Surface* surface = app.question.surface.is_open ? &app.question.surface : app.popup.surface.is_open ? &app.popup.surface : null;
	if (surface)
	{
		scroll_to(&surface.scroll, surface.scroll.target - lines * HOUR, surface.most);
		return;
	}
	Spring* scroll = null;
	float most;
	if (app.in_settings)
	{
		scroll = &app.settings_scroll;
		most = app.settings_most;
	}
	else if (app.mouse_x > app.width - TODO_WIDTH && has_todo_panel())
	{
		scroll = &app.todo_scroll;
		most = app.todo_most;
	}
	else if (app.view == AGENDA)
	{
		scroll = &app.list_scroll;
		most = app.list_most;
	}
	else if (app.view != MONTH)
	{
		scroll = &app.grid_scroll;
		most = app.grid_most;
	}
	if (scroll) scroll_to(scroll, scroll.target - lines * HOUR, most);
}

fn void scroll_to(Spring* scroll, float target, float most)
{
	target = math::clamp(target, 0.0f, most > 0 ? most : 0.0f);
	scroll.aim(target, look::seconds_for(target - scroll.value, app.look.is_animated));
	app.is_dirty = true;
}

fn void set_focus(ulong id) // By the keyboard
{
	app.focus = id;
	app.shows_focus = true;
	app.is_dirty = true;
	Part* part = app.parts.find(id);
	if (part && part.scroll)
	{
		float most = part.scroll == &app.todo_scroll ? app.todo_most : part.scroll == &app.list_scroll ? app.list_most
			: part.scroll == &app.settings_scroll ? app.settings_most
			: part.scroll == &app.popup.surface.scroll ? app.popup.surface.most
			: part.scroll == &app.question.surface.scroll ? app.question.surface.most : app.grid_most;
		float above = part.visible.y - part.box.y;
		float missing = part.box.height - part.visible.height;
		if (missing > 1)
		{
			bool is_above = above > 1 || part.box.y < app.height / 3;
			scroll_to(part.scroll, part.scroll.target + (is_above ? -missing - 24 : missing + 24), most);
		}
	}
}

fn bool focused_field(Field* field)
{
	Part* part = app.parts.find(app.focus);
	if (!part || part.action != FIELD) return false;
	*field = (Field)part.value;
	return true;
}

fn void on_text(String text)
{
	Field field;
	if (!focused_field(&field)) return;
	app.fields[field.ordinal].insert(text, true);
	app.is_dirty = true;
}

fn bool on_key(win::Key key, bool control, bool shift, bool alt)
{
	app.is_dirty = true;
	if (app.drag.kind != NONE)
	{
		if (key == ESCAPE)
		{
			end_drag(false);
			app.pressed = 0;
		}
		return true;
	}
	Field field;
	bool is_typing = focused_field(&field);
	if (key == TAB)
	{
		Part* part = app.parts.next(app.focus, !shift);
		if (part)
		{
			set_focus(part.id);
			if (part.action == FIELD) app.fields[(sz)part.value].select_all();
		}
		return true;
	}
	if (key == ESCAPE)
	{
		if (app.question.surface.is_open)
		{
			close_question();
		}
		else if (app.popup.surface.is_open)
		{
			close_popup();
		}
		else if (app.in_settings)
		{
			close_settings();
		}
		else
		{
			app.focus = 0;
		}
		return true;
	}
	if (is_typing && edit_key(field, key, control, shift)) return true;
	Part* part = app.parts.find(app.focus);
	if (key == ENTER && app.popup.surface.is_open && !app.question.surface.is_open && (control || is_typing))
	{
		save_popup();
		return true;
	}
	if (key == ENTER && is_typing && field == ADD)
	{
		add_todo();
		return true;
	}
	if (key == ENTER && is_typing && field == PC_NAME)
	{
		save_pc_name();
		return true;
	}
	if (part && !is_typing && (key == ENTER || key == SPACE))
	{
		app.shows_focus = true;
		if (key == SPACE && part.action == TODO)
		{
			finish(part.key.tcopy());
			return true;
		}
		act(part, false);
		return true;
	}
	if (app.question.surface.is_open || app.popup.surface.is_open || is_typing) return false;
	if (app.in_settings)
	{
		if (part && part.action == SET_OPACITY)
		{
			int step = shift ? 1 : 5;
			if (key == LEFT) { set_transparency_pct(app.look.transparency - step); return true; }
			if (key == RIGHT) { set_transparency_pct(app.look.transparency + step); return true; }
			if (key == HOME) { set_transparency_pct(0); return true; }
			if (key == END) { set_transparency_pct(100); return true; }
		}
		if (key == UP) { scroll_to(&app.settings_scroll, app.settings_scroll.target - HOUR, app.settings_most); return true; }
		if (key == DOWN) { scroll_to(&app.settings_scroll, app.settings_scroll.target + HOUR, app.settings_most); return true; }
		return false;
	}

	// Shortcuts of the window
	if (part && part.action == EVENT && alt) return move_event(part, key, shift);
	if (key == DELETE && part && (part.action == EVENT || part.action == TODO))
	{
		if (part.key.starts_with("holiday:")) return true;
		app.popup.origin = part.id;
		app.popup.kind = part.action == EVENT ? PopupKind.EVENT : PopupKind.TODO;
		app.popup.on = data::NO_DAY;
		load_popup(part.key.tcopy());
		if (part.action == EVENT && app.popup.entry.repeat.len > 0)
		{
			long occ_start;
			long occ_end;
			if (find_occurrence(part.key, part.value, &occ_start, &occ_end)) app.popup.on = dates::day_in(occ_start);
		}
		ask(REMOVE, 0);
		return true;
	}
	if (alt) return false;
	switch (key)
	{
		case LEFT:
		case PAGE_UP: go(-1);
		case RIGHT:
		case PAGE_DOWN: go(1);
		case UP: scroll_view(-1);
		case DOWN: scroll_view(1);
		case HOME:
		case LETTER_T: show(app.view, app.today);
		case LETTER_N: new_event(0, default_start(), 60, false);
		case LETTER_A: show(AGENDA, app.day);
		case LETTER_D: show(View.DAY, app.day);
		case LETTER_W: show(WEEK, app.day);
		case LETTER_M: show(MONTH, app.day);
		default: return false;
	}
	return true;
}

fn void scroll_view(float hours)
{
	if (app.view == AGENDA)
	{
		scroll_to(&app.list_scroll, app.list_scroll.target + hours * HOUR, app.list_most);
	}
	else if (app.view != MONTH)
	{
		scroll_to(&app.grid_scroll, app.grid_scroll.target + hours * HOUR, app.grid_most);
	}
}

fn bool move_event(Part* part, win::Key key, bool resizes) // With Alt and the arrow keys, what the mouse does by dragging
{
	Entry* e = app.is_open ? app.store.find(EVENT, part.key) : null;
	if (!e) return false;
	long by = 0;
	switch (key)
	{
		case UP: by = -15;
		case DOWN: by = 15;
		case LEFT: by = -dates::DAY_MINUTES;
		case RIGHT: by = dates::DAY_MINUTES;
		default: return false;
	}
	bool is_time = key == UP || key == DOWN;
	if ((e.all_day && is_time) || (resizes && !is_time)) return true;
	if (e.repeat.len > 0)
	{
		long occ_start = e.start;
		long occ_end = e.end;
		find_occurrence(part.key, part.value, &occ_start, &occ_end);
		Entry moved = e.copy();
		moved.start = occ_start + (resizes ? 0 : by);
		moved.end = occ_end + by;
		if (moved.end < moved.start + (resizes ? 15 : 0))
		{
			moved.free();
			return true;
		}
		ask_scope(part.id, moved, dates::day_in(occ_start), occ_start, false);
		app.shows_focus = true;
		return true;
	}
	Entry moved = e.copy();
	if (!resizes) moved.start += by;
	moved.end += by;
	if (moved.end < moved.start + (resizes ? 15 : 0))
	{
		moved.free();
		return true;
	}
	if (put(moved) && !is_time && !resizes) show(app.view, app.day + (int)(by / dates::DAY_MINUTES));
	app.shows_focus = true;
	return true;
}

fn bool edit_key(Field field, win::Key key, bool control, bool shift)
{
	Edit* edit = &app.fields[field.ordinal];
	Unit unit = control ? Unit.WORD : Unit.CHARACTER;
	switch (key)
	{
		case LEFT: edit.move(unit, false, shift);
		case RIGHT: edit.move(unit, true, shift);
		case HOME: edit.move(LINE, false, shift);
		case END: edit.move(LINE, true, shift);
		case BACKSPACE: edit.delete(unit, false);
		case DELETE: edit.delete(unit, true);
		case UP:
		case DOWN:
			bool is_down = key == DOWN;
			if (edit.has_lines)
			{
				move_line(field, is_down, shift);
				return true;
			}
			if (!form::step(&app.fields, field, is_down ? -1 : 1, app.today)) return false;
			edit.select_all();
		case ENTER:
			if (!edit.has_lines || control) return false;
			edit.insert("\n");
		case SPACE: return true; // Comes as text
		case LETTER_A:
			if (control) edit.select_all();
		case LETTER_C:
			if (control) win::copy(app.window, edit.selected());
		case LETTER_X:
			if (!control) break;
			win::copy(app.window, edit.selected());
			if (edit.selected().len > 0) edit.insert("");
		case LETTER_V:
			if (control) @pool() { edit.insert(win::paste(app.window)); };
		case LETTER_Z:
			if (control) edit.undo();
		default: return !control;
	}
	return true;
}

fn void move_line(Field field, bool is_down, bool selects)
{
	Edit* edit = &app.fields[field.ordinal];
	Box box = app.field_boxes[field.ordinal];
	String text = edit.str();
	Caret caret = render::caret_at(text, { .wraps = true }, box.width, edit::units_before(text, edit.caret));
	float y = caret.y + (is_down ? caret.height * 1.5f : -caret.height * 0.5f);
	edit.place(edit::byte_of(text, render::position_at(text, { .wraps = true }, box.width, caret.x, y)), selects);
}

fn sz field_position(Field field, float x, float y)
{
	Edit* edit = &app.fields[field.ordinal];
	Box box = app.field_boxes[field.ordinal];
	float scroll = app.field_scroll[field.ordinal];
	String text = edit.str();
	Style style = { .wraps = edit.has_lines };
	sz units = render::position_at(text, style, edit.has_lines ? box.width : 100000, edit.has_lines ? x - box.x : x - box.x + scroll,
		edit.has_lines ? y - box.y + scroll : 5);
	return edit::byte_of(text, units);
}
