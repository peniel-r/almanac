// What Almanac needs from Windows, apart from drawing.
module almanac::win;
import almanac::dates, almanac::look, std::os::win32;

alias Window = Win32_HWND;

struct SystemTime @private
{
	ushort year; ushort month; ushort weekday; ushort day; ushort hour; ushort minute; ushort second; ushort milliseconds;
}

struct ContrastTheme @private { uint size; uint flags; Char16* name; }
struct Margins @private { int left; int right; int top; int bottom; }

extern fn void get_local_time(SystemTime* time) @cname("GetLocalTime") @private;
extern fn Win32_BOOL parameters_info(uint action, uint size, void* value, uint flags) @cname("SystemParametersInfoW") @private;
extern fn uint system_color(int index) @cname("GetSysColor") @private;
extern fn int extend_frame(Window window, Margins* margins) @cname("DwmExtendFrameIntoClientArea") @private;
extern fn int set_attribute(Window window, uint attribute, void* value, uint size) @cname("DwmSetWindowAttribute") @private;
extern fn int dwm_flush() @cname("DwmFlush") @private;
extern fn void* get_proc_address(void* mod, ZString name) @cname("GetProcAddress") @private;
extern fn Win32_BOOL query_counter(long* value) @cname("QueryPerformanceCounter") @private;
extern fn Win32_BOOL query_frequency(long* value) @cname("QueryPerformanceFrequency") @private;
extern fn void* shell_execute(Window window, WString verb, WString file, WString parameters, WString folder, int show) @cname("ShellExecuteW") @private;
extern fn void* find_change(WString path, Win32_BOOL recursive, uint filter) @cname("FindFirstChangeNotificationW") @private;
extern fn Win32_BOOL next_change(void* handle) @cname("FindNextChangeNotification") @private;
extern fn void co_task_free(void* memory) @cname("CoTaskMemFree") @private;
extern fn void* browse_for_folder(BrowseInfo* info) @cname("SHBrowseForFolderW") @private;
extern fn Win32_BOOL path_from_list(void* list, Char16* path) @cname("SHGetPathFromIDListW") @private;
extern fn Win32_BOOL get_open_file_name(OpenFileName* info) @cname("GetOpenFileNameW") @private;
extern fn Win32_BOOL notify_icon(uint message, NotifyIcon* data) @cname("Shell_NotifyIconW") @private;
extern fn Win32_BOOL computer_name(Char16* name, uint* size) @cname("GetComputerNameW") @private;
extern fn uint module_file_name(void* handle, Char16* buffer, uint size) @cname("GetModuleFileNameW") @private;
extern fn int reg_open_key(Win32_HKEY key, WString subkey, uint options, uint access, Win32_HKEY* out) @cname("RegOpenKeyExW") @private;
extern fn int reg_set_value(Win32_HKEY key, WString name, uint reserved, uint type, void* data, uint size) @cname("RegSetValueExW") @private;
extern fn int reg_delete_value(Win32_HKEY key, WString name) @cname("RegDeleteValueW") @private;
extern fn int reg_close_key(Win32_HKEY key) @cname("RegCloseKey") @private;
extern fn void* create_popup_menu() @cname("CreatePopupMenu") @private;
extern fn Win32_BOOL append_menu(void* menu, uint flags, uptr id, WString text) @cname("AppendMenuW") @private;
extern fn Win32_BOOL set_menu_default(void* menu, uint item, Win32_BOOL by_pos) @cname("SetMenuDefaultItem") @private;
extern fn uint track_popup_menu(void* menu, uint flags, int x, int y, int reserved, Window window, void* rect) @cname("TrackPopupMenu") @private;
extern fn Win32_BOOL destroy_menu(void* menu) @cname("DestroyMenu") @private;
extern fn Win32_BOOL get_cursor_pos(Win32_POINT* pt) @cname("GetCursorPos") @private;

fn long now() // The local time, in minutes, as almanac::dates counts
{
	SystemTime t;
	get_local_time(&t);
	return dates::moment_of(dates::day_of(t.year, t.month, t.day), t.hour * 60 + t.minute);
}

fn int seconds_to_next_minute()
{
	SystemTime t;
	get_local_time(&t);
	return 60 - t.second;
}

fn double seconds() // Since some time, exact
{
	long count;
	long frequency;
	query_counter(&count);
	query_frequency(&frequency);
	return (double)count / (double)frequency;
}

extern fn Win32_BOOL process_times(void* process, ulong* created, ulong* ended, ulong* kernel, ulong* user) @cname("GetProcessTimes") @private;
extern fn void precise_time(ulong* time) @cname("GetSystemTimePreciseAsFileTime") @private;

fn double seconds_since_start() // Of the program
{
	ulong[4] times;
	ulong now;
	process_times((void*)(uptr)-1, &times[0], &times[1], &times[2], &times[3]);
	precise_time(&now);
	return (double)(now - times[0]) / 1e7;
}

fn void wait_for_screen() => dwm_flush();

// ---- How the user has set up Windows

enum Backdrop : (String id, String title)
{
	ACRYLIC  { "acrylic", "Acrylic" },
	MICA     { "mica", "Mica" },
	MICA_ALT { "mica-alt", "Mica Alt" },
	GLASS    { "glass", "Glass" },
	NONE     { "none", "None" },
}

struct Look
{
	Palette palette;
	Backdrop backdrop;
	int transparency; // 0 = default (translucent header, opaque body); 1..100 = percentage transparent
	bool is_animated;
	bool is_translucent;
	float text_scale;
}

fn bool Look.is_same(&self, Look* other)
{
	return self.backdrop == other.backdrop && self.transparency == other.transparency && self.is_animated == other.is_animated
		&& self.is_translucent == other.is_translucent && self.text_scale == other.text_scale && self.palette.is_same(&other.palette);
}

fn uint read_number(String key, String name, uint otherwise) @private => @pool()
{
	const Win32_HKEY CURRENT_USER = (Win32_HKEY)(uptr)0x80000001;
	uint value;
	uint size = 4;
	const uint AS_NUMBER = 0x10;
	WString wide_key = key.to_temp_wstring()!!;
	return win32::regGetValueW(CURRENT_USER, wide_key, name.to_temp_wstring()!!, AS_NUMBER, null, &value, &size) == 0 ? value : otherwise;
}

fn uint from_bgr(uint color) @private => 0xFF000000 | (color & 0xFF) << 16 | (color & 0xFF00) | (color >> 16 & 0xFF);

// --look light,accent=FFE600,scale=1.5 tries another setting of Windows without changing it. For tests
String pretended;

fn String pretend(String name) @private // The value of one of them, or its own name if it has none, or empty
{
	foreach (part : pretended.tsplit(","))
	{
		if (part == name) return part;
		if (part.starts_with(name) && part.len > name.len && part[name.len] == '=') return part[name.len + 1..];
	}
	return "";
}

fn float pretended_scale() => @pool()
{
	return (float)(pretend("scale").to_double() ?? 0);
}

fn Look look_now(String theme_pref = "", String accent_pref = "", String anim_pref = "", String trans_pref = "", String backdrop_pref = "", String opacity_pref = "", String text_pref = "") => @pool()
{
	const String PERSONALIZE = `Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`;
	Look look = { .backdrop = ACRYLIC, .is_animated = true, .is_translucent = read_number(PERSONALIZE, "EnableTransparency", 1) != 0 };
	Win32_BOOL animates = 1;
	if (parameters_info(0x1042, 0, &animates, 0)) look.is_animated = animates != 0;
	look.text_scale = (float)read_number(`Software\Microsoft\Accessibility`, "TextScaleFactor", 100) / 100;
	if (look.text_scale < 1 || look.text_scale > 2.25f) look.text_scale = 1;

	if (pretended.len == 0)
	{
		if (anim_pref == "on") look.is_animated = true;
		if (anim_pref == "off") look.is_animated = false;
		if (trans_pref == "on") look.is_translucent = true;
		if (trans_pref == "off") look.is_translucent = false;

		switch (backdrop_pref)
		{
			case "acrylic": look.backdrop = ACRYLIC;
			case "mica": look.backdrop = MICA;
			case "mica-alt": look.backdrop = MICA_ALT;
			case "glass": look.backdrop = GLASS;
			case "none": look.backdrop = NONE;
		}
		if (opacity_pref.len > 0)
		{
			int? pct = opacity_pref.to_int();
			if (try pct) look.transparency = pct < 0 ? 0 : pct > 100 ? 100 : pct;
		}
	}
	if (!look.is_translucent) look.backdrop = NONE;

	if (pretend("still").len > 0) look.is_animated = false;
	if (pretend("opaque").len > 0)
	{
		look.is_translucent = false;
		look.backdrop = NONE;
		look.transparency = 0;
	}

	ContrastTheme theme = { .size = ContrastTheme::size };
	bool is_pretended = pretend("contrast").len > 0;
	if (is_pretended || (parameters_info(0x42, theme.size, &theme, 0) && theme.flags & 1))
	{
		uint background = is_pretended ? 0xFF2D3236 : from_bgr(system_color(5)); // As "Dusk"
		uint text = is_pretended ? 0xFFFFFFFF : from_bgr(system_color(8));
		uint chosen = is_pretended ? 0xFFA1BFDE : from_bgr(system_color(13));
		uint on_chosen = is_pretended ? 0xFF212D3B : from_bgr(system_color(14));
		look.is_animated = false;
		look.is_translucent = false;
		look.backdrop = NONE;
		look.transparency = 0;
		look.palette = {
			.is_contrast = true, .is_dark = look::luminance(background) < 0.2f,
			.pastel = background, .well = background, .field = background, .frost = background, .text = text, .muted = text,
			.hairline = text, .accent = chosen, .on_accent = on_chosen, .negative = text,
			.ink = text
		};
		return look;
	}

	String other = pretend("accent");
	bool has_custom_accent = accent_pref.len > 0 || other.len > 0;
	uint accent = from_bgr(read_number(`Software\Microsoft\Windows\DWM`, "AccentColor", 0xFFD47800));
	if (accent_pref.len > 0) accent = look::accent_of(look::tint_named(accent_pref));
	if (other.len > 0) accent = (uint)(other.to_uint(16) ?? 0) | 0xFF000000;

	bool force_light = pretend("light").len > 0;
	bool force_dark = pretend("dark").len > 0;
	if (!force_light && !force_dark && look::palette_named(theme_pref, accent, has_custom_accent, &look.palette))
	{
		look::apply_text_color(&look.palette, text_pref);
		return look;
	}

	bool is_dark = read_number(PERSONALIZE, "AppsUseLightTheme", 1) == 0;
	if (theme_pref == "light") is_dark = false;
	if (theme_pref == "dark") is_dark = true;
	if (force_light) is_dark = false;
	if (force_dark) is_dark = true;
	look.palette = look::palette_create(accent, is_dark);
	if (!force_light && !force_dark) look::apply_text_color(&look.palette, text_pref);
	return look;
}

struct AccentPolicy @private { int state; int flags; uint color; int animation; }
struct WinCompAttrData @private { uint attribute; void* data; usz size; }
alias SetCompAttrFn @private = fn Win32_BOOL(Window, WinCompAttrData*);

fn bool set_glass(Window window, bool on) @private => @pool()
{
	void* user32 = win32::getModuleHandleW("user32.dll".to_temp_wstring()!!);
	if (!user32) return false;
	SetCompAttrFn set_comp = (SetCompAttrFn)get_proc_address(user32, "SetWindowCompositionAttribute");
	if (!set_comp) return false;
	AccentPolicy policy = { .state = on ? 3 : 0 }; // ACCENT_ENABLE_BLURBEHIND or ACCENT_DISABLED
	WinCompAttrData data = { .attribute = 19, .data = &policy, .size = AccentPolicy::size };
	return set_comp(window, &data) != 0;
}

fn void set_backdrop(Window window, Look* look) // Behind the title and the header
{
	Win32_BOOL is_dark = look.palette.is_dark ? 1 : 0;
	set_attribute(window, 20, &is_dark, 4);

	Backdrop kind = (look.is_translucent && !look.palette.is_contrast) ? look.backdrop : Backdrop.NONE;
	Margins all = { -1, -1, -1, -1 };
	Margins none;
	int type_none = 1;

	if (kind == GLASS)
	{
		// Glass uses SetWindowCompositionAttribute (not DWMWA_SYSTEMBACKDROP_TYPE) and requires zero extended frame margins
		extend_frame(window, &none);
		set_attribute(window, 38, &type_none, 4);
		if (set_glass(window, true)) return;
		kind = ACRYLIC; // Fall back to Acrylic if unavailable
	}

	set_glass(window, false);
	int dwm_type = 1;
	switch (kind)
	{
		case ACRYLIC: dwm_type = 3;
		case MICA: dwm_type = 2;
		case MICA_ALT: dwm_type = 4;
		default: dwm_type = 1;
	}
	bool typed = dwm_type != 1;
	extend_frame(window, typed ? &all : &none);
	if (typed) set_attribute(window, 38, &type_none, 4); // Cleanly transition between Mica, Mica Alt, and Acrylic
	set_attribute(window, 38, &dwm_type, 4);
	if (typed) dwm_flush();
}

// ---- Folders and programs

fn String documents() // Temporary
{
	Win32_KNOWNFOLDERID id = { 0xFDD39AD0, 0x238F, 0x46AF, x"ADB46C85480369C7" };
	return known_folder(&id);
}

fn String app_data() // Temporary
{
	Win32_KNOWNFOLDERID id = { 0x3EB685DB, 0x65F9, 0x4CF6, x"A03AE3EF65729F3D" };
	return known_folder(&id);
}

fn String known_folder(Win32_KNOWNFOLDERID* id) @private
{
	Win32_PWSTR path;
	defer co_task_free(path);
	if (win32::shGetKnownFolderPath(id, 0, null, &path) != 0) return ".";
	return string::tfrom_wstring((WString)path) ?? ".";
}

fn String pc_name() // Temporary, in small letters
{
	Char16[64] name;
	uint size = name.len;
	if (!computer_name(&name, &size)) return "pc";
	String text = string::tfrom_utf16(name[:size]) ?? "pc";
	return text.to_lower_tcopy();
}

fn void open_in_explorer(String path) => @pool()
{
	WString wide = path.to_temp_wstring() ?? null;
	if (wide) shell_execute(null, null, wide, null, null, 1);
}

struct BrowseInfo @private
{
	Window owner; void* root; Char16* name; WString title; uint flags; void* callback; iptr parameter; int image;
}

fn String? choose_folder(Window owner) // Temporary
{
	Char16[260] path;
	BrowseInfo info = { .owner = owner, .title = "The folder with your entries".to_temp_wstring()!!, .flags = 0x40 | 1 };
	void* list = browse_for_folder(&info);
	if (!list) return NOT_FOUND~;
	defer co_task_free(list);
	if (!path_from_list(list, &path)) return NOT_FOUND~;
	return string::tfrom_wstring((WString)&path);
}

struct OpenFileName @private
{
	uint size; Window owner; void* instance; Char16* filter; Char16* custom_filter; uint max_custom_filter; uint filter_index;
	Char16* file; uint max_file; Char16* file_title; uint max_file_title; Char16* initial_dir; Char16* title;
	uint flags; ushort file_offset; ushort file_extension; Char16* def_ext; iptr cust_data; void* hook; Char16* template_name;
	void* pv_reserved; uint dw_reserved; uint flags_ex;
}

fn String? choose_ics_file(Window owner) // Temporary
{
	const String FILTER = "Calendar files (*.ics)\0*.ics\0All files (*.*)\0*.*\0\0";
	Char16[FILTER.len] filter;
	foreach (i, c : FILTER) filter[i] = c;
	Char16[1024] path;
	OpenFileName info = {
		.size = OpenFileName::size, .owner = owner, .filter = &filter, .file = &path, .max_file = path.len,
		.title = "Import calendar (.ics)".to_temp_wstring()!!, .flags = 0x1000 | 0x800 | 0x8
	};
	if (!get_open_file_name(&info)) return NOT_FOUND~;
	return string::tfrom_wstring((WString)&path);
}

// A handle that is signaled when a file in the folder has changed, or null
fn void* watch(String folder) => @pool()
{
	const uint NAMES_AND_WRITES = 1 | 0x10;
	void* handle = find_change(folder.to_temp_wstring()!!, 0, NAMES_AND_WRITES);
	return handle == win32::INVALID_HANDLE_VALUE ? null : handle;
}

fn void watch_on(void* handle) => next_change(handle);

// ---- The clipboard

const uint UNICODE_TEXT @private = 13;

fn String paste(Window window) // Temporary
{
	if (!win32::openClipboard(window)) return "";
	defer win32::closeClipboard();
	void* data = win32::getClipboardData(UNICODE_TEXT);
	if (!data) return "";
	void* text = win32::globalLock(data);
	if (!text) return "";
	defer win32::globalUnlock(data);
	return string::tfrom_wstring((WString)text) ?? "";
}

fn void copy(Window window, String text) => @pool()
{
	Char16[]? wide = text.to_temp_utf16();
	if (catch wide) return;
	if (text.len == 0 || !win32::openClipboard(window)) return;
	defer win32::closeClipboard();
	win32::emptyClipboard();
	void* data = win32::globalAlloc(2, (usz)(wide.len + 1) * 2);
	if (!data) return;
	Char16* to = win32::globalLock(data);
	mem::copy(to, wide.ptr, wide.len * 2);
	to[wide.len] = 0;
	win32::globalUnlock(data);
	if (!win32::setClipboardData(UNICODE_TEXT, data)) win32::globalFree(data);
}

// ---- Notifications

struct NotifyIcon @private
{
	uint size; Window window; uint id; uint flags; uint message; void* icon; Char16[128] tip; uint state; uint state_mask;
	Char16[256] text; uint version; Char16[64] title; uint info_flags; char[16] guid; void* balloon;
}

fn void put_text(Char16[] field, String text) @private => @pool()
{
	Char16[]? wide = text.to_temp_utf16();
	if (catch wide) return;
	sz length = wide.len < field.len ? wide.len : field.len - 1;
	foreach (i, c : wide[:length]) field[i] = c;
	field[length] = 0;
}

fn bool add_tray_icon(Window window, uint message)
{
	NotifyIcon icon = { .size = NotifyIcon::size, .window = window, .id = 1, .flags = 1 | 2 | 4, .message = message,
	                    .icon = win32::loadIconW(win32::getModuleHandleW(null), (WString)(uptr)1) };
	put_text(&icon.tip, "Almanac");
	return notify_icon(1, &icon) != 0 || notify_icon(0, &icon) != 0;
}

fn bool notify(Window window, uint message, String title, String text) // An icon in the tray while it is shown
{
	NotifyIcon icon = { .size = NotifyIcon::size, .window = window, .id = 1, .flags = 1 | 2 | 4 | 0x10, .message = message,
	                    .icon = win32::loadIconW(win32::getModuleHandleW(null), (WString)(uptr)1), .info_flags = 4 | 0x80 };
	put_text(&icon.tip, "Almanac");
	put_text(&icon.title, title);
	put_text(&icon.text, text.len > 0 ? text : " ");
	return notify_icon(1, &icon) != 0 || notify_icon(0, &icon) != 0;
}

fn void end_notification(Window window)
{
	NotifyIcon icon = { .size = NotifyIcon::size, .window = window, .id = 1 };
	notify_icon(2, &icon);
}

// Native context menu for the tray icon (W8): 1 = Open, 2 = Quit, 0 = cancelled
fn int tray_menu(Window window) => @pool()
{
	void* menu = create_popup_menu();
	if (!menu) return 0;
	defer destroy_menu(menu);
	append_menu(menu, 0, 1, "Open".to_temp_wstring()!!);
	append_menu(menu, 0, 2, "Quit".to_temp_wstring()!!);
	set_menu_default(menu, 1, 0);
	Win32_POINT pt;
	get_cursor_pos(&pt);
	win32::setForegroundWindow(window);
	uint chosen = track_popup_menu(menu, 0x0100 | 0x0002 | 0x0080, pt.x, pt.y, 0, window, null);
	post_message(window, 0, 0, 0);
	return (int)chosen;
}

// ---- Start with Windows

const String RUN_KEY @private = `Software\Microsoft\Windows\CurrentVersion\Run`;

fn bool starts_with_windows() => @pool()
{
	const Win32_HKEY CURRENT_USER = (Win32_HKEY)(uptr)0x80000001;
	uint size = 0;
	return win32::regGetValueW(CURRENT_USER, RUN_KEY.to_temp_wstring()!!, "Almanac".to_temp_wstring()!!, 2, null, null, &size) == 0 && size > 0;
}

fn bool set_start_with_windows(bool on) => @pool()
{
	const Win32_HKEY CURRENT_USER = (Win32_HKEY)(uptr)0x80000001;
	Win32_HKEY key;
	if (reg_open_key(CURRENT_USER, RUN_KEY.to_temp_wstring()!!, 0, 0x0002, &key) != 0) return false;
	defer reg_close_key(key);
	WString name = "Almanac".to_temp_wstring()!!;
	if (!on)
	{
		int status = reg_delete_value(key, name);
		return status == 0 || status == 2; // ERROR_FILE_NOT_FOUND: already off
	}
	Char16[1024] path;
	uint len = module_file_name(null, &path, path.len);
	if (len == 0 || len >= path.len) return false;
	String? exe = string::tfrom_utf16(path[:len]);
	if (catch exe) return false;
	String cmd = string::tformat(`"%s" --tray`, exe);
	WString? z = cmd.to_temp_wstring();
	if (catch z) return false;
	uint units = 0;
	while (z[units] != 0) units++;
	return reg_set_value(key, name, 0, 1, z, (units + 1) * 2) == 0;
}
