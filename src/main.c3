// The window and its messages. It draws only when something has changed, and otherwise sleeps until the user, the folder or
// the next reminder wakes it.
module almanac;
import almanac::app, almanac::data, almanac::dates, almanac::edit, almanac::look, almanac::render, almanac::settings;
import almanac::accessible, almanac::form, almanac::ui, almanac::win, std::os::win32, std::io, std::math, std::collections::list;

const uint TRAY_MESSAGE = 0x8001;
const uint SMALLEST_WIDTH = 480;
const uint SMALLEST_HEIGHT = 360;

struct Main
{
	win::Window window;
	float scale;       // Physical pixels for one of ours, with the text size of Windows
	bool is_drawn;     // The device is ready
	bool is_hidden;    // Minimized or in the notification area
	bool has_tray;     // Persistent icon in the notification area
	bool is_quitting;
	bool is_tracking;  // The mouse is known to be inside
	void* folder;      // Signaled when a file changes
	double look_at;    // When to read the files again: programs write in several steps
	long reminded;     // Everything up to this moment has been reminded of
	int open_day;      // What a notification is about
	Char16 half;       // The first half of a character of two units
	String settings_path;
	String folder_argument;
	win::SingleInstance instance;
	uint taskbar_message;
	int bench;
	double started;    // After so many seconds the window had its first picture
}

Main main_window;

fn int main(String[] arguments) @winmain
{
	Main* m = &main_window;
	bool is_shown = true;
	bool is_tray = false;
	// @winmain passes only the command-line arguments (no program name at index 0)
	for (sz i = 0; i < arguments.len; i++)
	{
		if (arguments[i] == "--folder" && i + 1 < arguments.len) m.folder_argument = arguments[++i];
		if (arguments[i] == "--look" && i + 1 < arguments.len) win::pretended = arguments[++i];
		if (arguments[i] == "--bench") m.bench = 200;
		if (arguments[i] == "--hidden") is_shown = false; // For tests: it does not take the focus
		if (arguments[i] == "--tray") is_tray = true;     // Start in the notification area
	}
	read_settings();
	if (m.bench == 0)
	{
		m.instance = win::take_instance(app::settings_of().folder, !is_tray);
		if (!m.instance.mutex)
		{
			app::settings_of().free();
			if (m.settings_path.len > 0) m.settings_path.free(mem);
			return 0;
		}
	}
	m.taskbar_message = win::register_taskbar_message();
	win::start_com();
	app::start();
	m.reminded = app::app.now;
	if (!open_window(is_shown, is_tray))
	{
		win::say("Almanac could not open its window.");
		return 1;
	}
	watch_folder();
	int code = m.bench > 0 ? bench() : run();
	if (m.bench == 0) save_settings();
	win::end_notification(m.window);
	win::unwatch(m.folder);
	win::release_instance(&m.instance);
	render::close();
	app::stop();
	app::settings_of().free();
	if (m.settings_path.len > 0) m.settings_path.free(mem);
	return code;
}

fn void read_settings() => @pool()
{
	Settings* s = app::settings_of();
	String folder = string::tformat(`%s\Almanac`, win::app_data());
	main_window.settings_path = string::format(mem, `%s\settings.json`, folder);
	s.read((String)file::load_temp(main_window.settings_path) ?? "");
	if (s.pc.len == 0) data::set_text(&s.pc, win::pc_name());
	if (s.folder.len == 0) data::set_text(&s.folder, string::tformat(`%s\Almanac`, win::documents()));
	if (main_window.folder_argument.len > 0) data::set_text(&s.folder, main_window.folder_argument);
}

fn void save_settings() => @pool()
{
	Settings* s = app::settings_of();
	if (main_window.folder_argument.len > 0) return; // Another folder for once, such as the examples
	win::make_folder(string::tformat(`%s\Almanac`, win::app_data()));
	(void)data::replace_file(main_window.settings_path, s.write());
}

// ---- The window

fn bool open_window(bool is_shown, bool is_tray)
{
	Main* m = &main_window;
	int[4] at = app::settings_of().window;
	m.window = win::create_window(&on_message, SMALLEST_WIDTH, SMALLEST_HEIGHT, at[2] > 0 ? &at : null);
	if (!m.window) return false;
	app::app.window = m.window;
	win::set_backdrop(m.window, &app::app.look);
	if (is_tray)
	{
		m.is_hidden = true;
		m.has_tray = win::add_tray_icon(m.window, TRAY_MESSAGE);
		return true;
	}
	if (!ensure_drawn()) return false;
	draw(); // Before it is shown, so it is never empty
	win::show(m.window, is_shown, app::settings_of().is_maximized);
	m.started = win::seconds_since_start();
	return true;
}

fn bool ensure_drawn()
{
	Main* m = &main_window;
	if (m.is_drawn) return true;
	resize();
	if (catch render::open(m.window, physical(app::app.width), physical(app::app.height), m.scale)) return false;
	m.is_drawn = true;
	return true;
}

fn void show_from_tray()
{
	Main* m = &main_window;
	m.is_hidden = false;
	if (ensure_drawn())
	{
		resize();
		draw();
	}
	win::bring_to_front(m.window);
}

fn void quit_app()
{
	Main* m = &main_window;
	if (m.is_quitting) return;
	m.is_quitting = true;
	if (!m.is_hidden) win::remember_place(m.window, &app::settings_of().window, &app::settings_of().is_maximized);
	win32::postQuitMessage(0);
}

fn uint physical(float length) => (uint)math::max(1.0f, math::round(length * main_window.scale));

fn void resize()
{
	Main* m = &main_window;
	int[2] size = win::client_size(m.window);
	if (size[0] == 0 || size[1] == 0) return;
	m.scale = win::pretended_scale() > 0 ? win::pretended_scale() : (float)win::dpi(m.window) / 96 * app::app.look.text_scale;
	app::app.width = (float)size[0] / m.scale;
	app::app.height = (float)size[1] / m.scale;
	app::app.must_jump = true;
	app::app.is_dirty = true;
	if (m.is_drawn) if (catch render::resize((uint)size[0], (uint)size[1], m.scale)) reopen();
}

fn void reopen() // The device was lost
{
	Main* m = &main_window;
	render::close();
	m.is_drawn = @ok(render::open(m.window, physical(app::app.width), physical(app::app.height), m.scale));
	app::app.is_dirty = true;
}

fn void draw()
{
	if (!main_window.is_drawn) return;
	if (catch app::frame()) reopen();
	accessible::tell();
	win::place_candidates(main_window.window, app::app.caret, main_window.scale);
}

// ---- Waiting

fn int run()
{
	Main* m = &main_window;
	while (true)
	{
		while (try message = win::next_message())
		{
			if (!message) return 0;
		}
		if (win::folder_changed)
		{
			win::folder_changed = false;
			watch_folder();
		}
		app::on_minute();
		remind();
		if (m.look_at > 0 && win::seconds() >= m.look_at)
		{
			m.look_at = 0;
			app::on_files_changed();
			app::app.is_dirty = true;
		}
		bool is_wake = app::app.wake_at > 0 && win::seconds() >= app::app.wake_at;
		if (!m.is_hidden && (app::app.is_dirty || app::app.is_moving || is_wake))
		{
			draw();
			if (app::app.is_moving)
			{
				win::wait_for_screen(); // One frame for each picture of the screen
				continue;
			}
			if (app::app.is_dirty) continue;
		}
		if (win::wait(m.folder, time_to_sleep()))
		{
			win::watch_on(m.folder);
			m.look_at = win::seconds() + 0.15;
		}
	}
}

fn uint time_to_sleep() // In milliseconds
{
	Main* m = &main_window;
	double seconds = 1e6;
	double now = win::seconds();
	if (!m.is_hidden)
	{
		seconds = win::seconds_to_next_minute(); // The line of the current time, while it can be seen
		if (app::app.wake_at > 0) seconds = math::min(seconds, app::app.wake_at - now);
	}
	if (m.look_at > 0) seconds = math::min(seconds, m.look_at - now);
	if (app::app.is_open)
	{
		data::Reminder? next = data::next_reminder(&app::app.store, m.reminded);
		if (try next) seconds = math::min(seconds, (double)(next.at - win::now()) * 60 - 60 + win::seconds_to_next_minute());
	}
	return seconds < 0.001 ? 1 : (uint)(seconds * 1000) + 1;
}

fn void watch_folder()
{
	win::unwatch(main_window.folder);
	main_window.folder = win::watch(app::settings_of().folder);
}

fn void remind()
{
	Main* m = &main_window;
	long now = app::app.now;
	if (!app::app.is_open || now <= m.reminded) return;
	while (try next = data::next_reminder(&app::app.store, m.reminded))
	{
		if (next.at > now) break;
		m.reminded = next.at;
		m.open_day = dates::day_in(next.start);
		// Several at the same minute become one notification, so none replaces another
		@pool()
		{
			DString titles;
			titles.tinit();
			Moments moments;
			moments.init(mem);
			defer moments.free();
			data::occurrences(&moments, &app::app.store, dates::day_in(next.at), dates::day_in(next.at) + 8);
			foreach (&one : moments)
			{
				if (one.entry.remind == data::NO_REMINDER || one.start - one.entry.remind != next.at) continue;
				if (titles.len() > 0) titles.append_string("\n");
				titles.appendf("%s, %s", one.entry.title, form::span_text(one.start, one.end, one.entry.all_day));
			}
			if (!win::notify(m.window, TRAY_MESSAGE, "Almanac", titles.str_view())) app::report("A reminder was not shown");
		};
	}
	m.reminded = now;
}

// ---- Messages

fn Win32_LRESULT on_message(win::Window window, Win32_UINT message, Win32_WPARAM w, Win32_LPARAM l) => @pool()
{
	Main* m = &main_window;
	if (m.window == null) return win32::defWindowProcW(window, message, w, l);
	float x = (float)(short)(l & 0xFFFF) / m.scale;
	float y = (float)(short)(l >> 16 & 0xFFFF) / m.scale;
	if (m.instance.show_message != 0 && message == m.instance.show_message)
	{
		show_from_tray();
		return 0;
	}
	if (m.taskbar_message != 0 && message == m.taskbar_message)
	{
		if (m.has_tray) win::add_tray_icon(window, TRAY_MESSAGE);
		return 0;
	}
	switch (message)
	{
		case win32::WM_MOUSEMOVE:
			if (!m.is_tracking)
			{
				win::track_mouse(window);
				m.is_tracking = true;
			}
			if (app::on_mouse_move(x, y)) app::app.is_dirty = true;
			return 0;
		case win::WM_SETCURSOR:
			if ((l & 0xFFFF) != win::INSIDE || !app::is_at_edge()) return win32::defWindowProcW(window, message, w, l);
			win::show_size_cursor();
			return 1;
		case win32::WM_MOUSELEAVE:
			m.is_tracking = false;
			app::on_mouse_leave();
			return 0;
		case win32::WM_LBUTTONDOWN:
		case win::WM_LBUTTONDBLCLK:
			win::capture(window);
			app::on_mouse_down(x, y, message == win::WM_LBUTTONDBLCLK);
			return 0;
		case win32::WM_LBUTTONUP:
			app::on_mouse_up(x, y);
			win::release_capture();
			return 0;
		case win32::WM_CAPTURECHANGED: // Such as by Alt+Tab while dragging
			if (app::app.drag.kind != NONE) app::end_drag(false);
			app::app.is_selecting = false;
			app::app.pressed = 0;
			app::app.is_dirty = true;
			return 0;
		case win32::WM_MOUSEWHEEL:
			app::on_wheel((float)(short)(w >> 16 & 0xFFFF) / 120);
			return 0;
		case win32::WM_XBUTTONDOWN:
			app::go((w >> 16 & 0xFFFF) == 1 ? -1 : 1);
			return 1;
		case win32::WM_SYSKEYDOWN:
			// Alt with an arrow moves an event. Everything else, such as Alt+F4, belongs to Windows
			if (app::on_key((win::Key)(int)w, win::is_down(CONTROL), win::is_down(SHIFT), true) && w != 0x12) return 0;
		case win32::WM_KEYDOWN:
			if (app::on_key((win::Key)(int)w, win::is_down(CONTROL), win::is_down(SHIFT), false)) return 0;
		case win32::WM_CHAR:
			on_unit((Char16)w);
			return 0;
		case win32::WM_SIZE:
			m.is_hidden = w == 1;
			if (!m.is_hidden)
			{
				resize();
				draw();
			}
			return 0;
		case win32::WM_DPICHANGED:
			win::take_place(window, l);
			resize();
			return 0;
		case win32::WM_GETMINMAXINFO:
			win::set_smallest(window, l, SMALLEST_WIDTH, SMALLEST_HEIGHT);
			return 0;
		case win32::WM_PAINT:
			win::validate(window);
			app::app.is_dirty = true;
			draw(); // Also while Windows runs its own loop, such as when the window is moved
			return 0;
		case win::WM_ERASEBKGND: return 1;
		case win::WM_NCACTIVATE: return win32::defWindowProcW(window, message, 1, l); // The backdrop stays when another window is active
		case win::WM_SETTINGCHANGE:
		case win32::WM_DWMCOLORIZATIONCOLORCHANGED:
		case win::WM_THEMECHANGED:
			if (!app::on_look_changed() && message != win::WM_THEMECHANGED) return 0;
			win::set_backdrop(window, &app::app.look);
			resize();
			return 0;
		case win::WM_GETOBJECT:
			Win32_LRESULT? provider = accessible::answer(window, w, l);
			if (try provider) return provider;
		case TRAY_MESSAGE:
			on_tray((uint)l);
			return 0;
		case win::WM_QUERYENDSESSION:
			return 1;
		case win::WM_ENDSESSION:
			if (w != 0)
			{
				if (!m.is_hidden) win::remember_place(window, &app::settings_of().window, &app::settings_of().is_maximized);
				if (m.bench == 0) save_settings();
				win::end_notification(window);
			}
			return 0;
		case win32::WM_CLOSE:
			if (app::app.popup.surface.is_open && !app::leave_popup()) return 0; // Something in it is wrong. It says what
			win::remember_place(window, &app::settings_of().window, &app::settings_of().is_maximized);
			if (m.bench == 0 && !m.is_quitting)
			{
				save_settings();
				if (win::add_tray_icon(window, TRAY_MESSAGE))
				{
					m.has_tray = true;
					m.is_hidden = true;
					win::hide_window(window);
					return 0;
				}
			}
			win32::postQuitMessage(0);
			return 0;
	}
	return win32::defWindowProcW(window, message, w, l);
}

fn void on_unit(Char16 unit)
{
	Main* m = &main_window;
	if (unit < 0x20 || unit == 0x7F) return;
	if (unit >= 0xD800 && unit < 0xDC00)
	{
		m.half = unit;
		return;
	}
	Char16[2] units = { m.half, unit };
	bool is_pair = m.half != 0 && unit >= 0xDC00 && unit < 0xE000;
	m.half = 0;
	String? text = string::tfrom_utf16(is_pair ? units[:2] : units[1:1]);
	if (try text) app::on_text(text);
}

fn void on_tray(uint event)
{
	const uint CLICKED = 0x405;
	const uint TIMED_OUT = 0x404;
	const uint BUTTON_UP = 0x202;
	const uint RBUTTON_UP = 0x205;
	const uint CONTEXT_MENU = 0x7B;
	uint what = event & 0xFFFF;
	if (what == RBUTTON_UP || what == CONTEXT_MENU)
	{
		int chosen = win::tray_menu(main_window.window);
		if (chosen == 1) show_from_tray();
		if (chosen == 2) quit_app();
		return;
	}
	if (what == CLICKED || what == BUTTON_UP)
	{
		show_from_tray();
		if (what == CLICKED) app::show(app::app.view, main_window.open_day);
	}
	if (!main_window.has_tray && (what == CLICKED || what == TIMED_OUT || what == BUTTON_UP)) win::end_notification(main_window.window);
}

// ---- Measuring, for tools/bench.ps1

fn int bench()
{
	Main* m = &main_window;
	win::set_size(m.window, 1200, 800);
	while (try win::next_message());
	resize();
	app::show(WEEK, app::app.today);
	double worst;
	double total;
	for (int i = 0; i < m.bench; i++)
	{
		if (i % 40 == 0) app::go(i % 80 == 0 ? 1 : -1); // The most expensive moment: two weeks at the same time
		double begin = win::seconds();
		draw();
		double took = win::seconds() - begin;
		total += took;
		worst = math::max(worst, took);
		win::wait_for_screen();
	}
	double begin = win::seconds();
	(void)app::app.store.reload();
	io::printfn(`{"start_ms":%.1f,"frame_ms":%.2f,"worst_frame_ms":%.2f,"read_ms":%.1f,"entries":%d}`, m.started * 1000, total * 1000 / m.bench, worst * 1000,
		(win::seconds() - begin) * 1000, app::app.store.entries[0].len());
	return 0;
}
