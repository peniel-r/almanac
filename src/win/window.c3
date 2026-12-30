// The window, its messages, keys and the caret.
module almanac::win;
import almanac::look, std::os::win32, std::time::clock;

const uint WM_ERASEBKGND = 0x14;
const uint WM_SETTINGCHANGE = 0x1A;
const uint WM_NCACTIVATE = 0x86;
const uint WM_GETOBJECT = 0x3D;
const uint WM_THEMECHANGED = 0x31A;
const uint WM_LBUTTONDBLCLK = 0x203;
const uint WM_QUERYENDSESSION = 0x11;
const uint WM_ENDSESSION = 0x16;

constset Key : int
{
	BACKSPACE = 0x08,
	TAB = 0x09,
	ENTER = 0x0D,
	SHIFT = 0x10,
	CONTROL = 0x11,
	ESCAPE = 0x1B,
	SPACE = 0x20,
	PAGE_UP = 0x21,
	PAGE_DOWN = 0x22,
	END = 0x23,
	HOME = 0x24,
	LEFT = 0x25,
	UP = 0x26,
	RIGHT = 0x27,
	DOWN = 0x28,
	DELETE = 0x2E,
	LETTER_A = 'A',
	LETTER_C = 'C',
	LETTER_D = 'D',
	LETTER_M = 'M',
	LETTER_N = 'N',
	LETTER_T = 'T',
	LETTER_V = 'V',
	LETTER_W = 'W',
	LETTER_X = 'X',
	LETTER_Z = 'Z',
}

struct TrackMouse @private { uint size; uint flags; Window window; uint time; }
struct Composition @private { uint style; Win32_POINT at; Win32_RECT area; }

extern fn uint get_dpi(Window window) @cname("GetDpiForWindow") @private;
extern fn void* set_capture(Window window) @cname("SetCapture") @private;
extern fn Win32_BOOL release_mouse() @cname("ReleaseCapture") @private;
extern fn Win32_BOOL track_event(TrackMouse* data) @cname("TrackMouseEvent") @private;
extern fn Win32_BOOL validate_rect(Window window, void* rect) @cname("ValidateRect") @private;
extern fn Win32_BOOL set_placement(Window window, Win32_WINDOWPLACEMENT* placement) @cname("SetWindowPlacement") @private;
extern fn void* monitor_of(Window window, uint flags) @cname("MonitorFromWindow") @private;
extern fn void* monitor_at(Win32_RECT* rect, uint flags) @cname("MonitorFromRect") @private;
extern fn Win32_BOOL monitor_info(void* monitor, Win32_MONITORINFO* info) @cname("GetMonitorInfoW") @private;
extern fn Win32_BOOL close_change(void* handle) @cname("FindCloseChangeNotification") @private;
extern fn uint wait_messages(uint count, void** handles, uint milliseconds, uint wake, uint flags) @cname("MsgWaitForMultipleObjectsEx") @private;
extern fn int co_initialize(void* reserved, uint mode) @cname("CoInitializeEx") @private;
extern fn void* imm_get_context(Window window) @cname("ImmGetContext") @private;
extern fn Win32_BOOL imm_release_context(Window window, void* context) @cname("ImmReleaseContext") @private;
extern fn Win32_BOOL imm_set_composition(void* context, Composition* place) @cname("ImmSetCompositionWindow") @private;
extern fn void* create_mutex(void* security, Win32_BOOL initial_owner, WString name) @cname("CreateMutexW") @private;
extern fn uint get_last_error() @cname("GetLastError") @private;
extern fn Win32_BOOL close_handle(void* handle) @cname("CloseHandle") @private;
extern fn Window find_window_ex(Window parent, Window after, WString class_name, WString title) @cname("FindWindowExW") @private;
extern fn uint register_message(WString name) @cname("RegisterWindowMessageW") @private;
extern fn Win32_BOOL post_message(Window window, uint message, Win32_WPARAM w, Win32_LPARAM l) @cname("PostMessageW") @private;
extern fn uint window_process(Window window, uint* process_id) @cname("GetWindowThreadProcessId") @private;
extern fn Win32_BOOL allow_foreground(uint process_id) @cname("AllowSetForegroundWindow") @private;
extern fn Win32_BOOL is_window_visible(Window window) @cname("IsWindowVisible") @private;

bool folder_changed; // The user has chosen another folder

fn void start_com() => co_initialize(null, 2); // For the choice of a folder and for screen readers

fn void say(String text) => @pool()
{
	win32::messageBoxW(null, text.to_temp_wstring()!!, "Almanac".to_temp_wstring()!!, 0x10);
}

fn bool is_down(Key key) => win32::getKeyState((int)key) < 0;
fn uint dpi(Window window) => get_dpi(window);
fn void capture(Window window) => set_capture(window);
fn void release_capture() => release_mouse();
fn void validate(Window window) => validate_rect(window, null);
const uint WM_SETCURSOR = 0x20;
const int INSIDE = 1; // HTCLIENT

fn void show_size_cursor() => win32::setCursor(win32::loadCursorW(null, (WString)(uptr)32645)); // IDC_SIZENS

fn void track_mouse(Window window) => track_event(&&(TrackMouse) { TrackMouse::size, 2, window, 0 });
fn void make_folder(String path) => @pool() { win32::createDirectoryW(path.to_temp_wstring()!!, null); }

// `at` is left, top, width and height in physical pixels, or null
fn Window create_window(Win32_WNDPROC on_message, int smallest_width, int smallest_height, int[4]* at) => @pool()
{
	Win32_HMODULE instance = win32::getModuleHandleW(null);
	WString name = "Almanac".to_temp_wstring()!!;
	Win32_WNDCLASSEXW type = {
		.cbSize = Win32_WNDCLASSEXW::size, .style = 8, .lpfnWndProc = on_message, .hInstance = (Win32_HINSTANCE)instance,
		.hIcon = win32::loadIconW((Win32_HINSTANCE)instance, (WString)(uptr)1), .hCursor = win32::loadCursorW(null, (WString)(uptr)32512),
		.lpszClassName = name
	};
	win32::registerClassExW(&type);
	const uint USE_DEFAULT = 0x80000000;
	const uint NO_BITMAP = 0x00200000;     // The picture comes from DirectComposition
	const uint OVERLAPPED = 0x00CF0000;
	Window window = win32::createWindowExW(NO_BITMAP, name, name, OVERLAPPED, (int)USE_DEFAULT, 0, 1200, 800, null, null, (Win32_HINSTANCE)instance, null);
	if (!window) return null;
	if (at)
	{
		// Only if that place still exists: a monitor may be gone
		Win32_RECT rect = { (*at)[0], (*at)[1], (*at)[0] + (*at)[2], (*at)[1] + (*at)[3] };
		if (monitor_at(&rect, 0)) win32::setWindowPos(window, null, rect.left, rect.top, (*at)[2], (*at)[3], 0x14);
	}
	else
	{
		float scale = (float)get_dpi(window) / 96;
		Win32_MONITORINFO info = { .cbSize = Win32_MONITORINFO::size };
		monitor_info(monitor_of(window, 2), &info);
		int width = min((int)(1200 * scale), info.rcWork.right - info.rcWork.left);
		int height = min((int)(800 * scale), info.rcWork.bottom - info.rcWork.top);
		win32::setWindowPos(window, null, (info.rcWork.left + info.rcWork.right - width) / 2, (info.rcWork.top + info.rcWork.bottom - height) / 2,
			width, height, 0x14);
	}
	return window;
}

fn void show(Window window, bool is_active, bool is_maximized)
{
	win32::showWindow(window, !is_active ? 4 : is_maximized ? 3 : 1);
}

fn int[2] client_size(Window window)
{
	Win32_RECT rect;
	win32::getClientRect(window, &rect);
	return { rect.right, rect.bottom };
}

fn void set_size(Window window, int width, int height) // Of the inside
{
	Win32_RECT inner;
	Win32_RECT outer;
	win32::getClientRect(window, &inner);
	win32::getWindowRect(window, &outer);
	win32::setWindowPos(window, null, 0, 0, width + outer.right - outer.left - inner.right, height + outer.bottom - outer.top - inner.bottom, 0x16);
}

fn void take_place(Window window, Win32_LPARAM l) // That Windows proposes on another monitor
{
	Win32_RECT* r = (Win32_RECT*)(void*)(uptr)l;
	win32::setWindowPos(window, null, r.left, r.top, r.right - r.left, r.bottom - r.top, 0x14);
}

fn void set_smallest(Window window, Win32_LPARAM l, int width, int height)
{
	float scale = (float)get_dpi(window) / 96;
	Win32_MINMAXINFO* info = (Win32_MINMAXINFO*)(void*)(uptr)l;
	info.ptMinTrackSize = { (int)(width * scale), (int)(height * scale) };
}

fn void remember_place(Window window, int[4]* at, bool* is_maximized)
{
	Win32_WINDOWPLACEMENT placement = { .length = Win32_WINDOWPLACEMENT::size - Win32_RECT::size };
	*is_maximized = win32::isZoomed(window) != 0;
	Win32_RECT r;
	win32::getWindowRect(window, &r);
	if (win32::getWindowPlacement(window, &placement) && placement.showCmd != 1)
	{
		r = placement.rcNormalPosition; // Close enough: it counts from the work area
	}
	*at = { r.left, r.top, r.right - r.left, r.bottom - r.top };
}

fn void bring_to_front(Window window)
{
	Win32_WINDOWPLACEMENT placement = { .length = Win32_WINDOWPLACEMENT::size - Win32_RECT::size };
	win32::getWindowPlacement(window, &placement);
	if (!is_window_visible(window)) win32::showWindow(window, placement.showCmd == 3 ? 3 : 5);
	if (placement.showCmd == 2) win32::showWindow(window, 9);
	win32::setForegroundWindow(window);
}

fn void hide_window(Window window) => win32::showWindow(window, 0);

struct SingleInstance
{
	void* mutex;
	uint show_message;
}

fn ulong folder_hash(String folder) @private
{
	while (folder.len > 0 && (folder[folder.len - 1] == '\\' || folder[folder.len - 1] == '/')) folder = folder[:folder.len - 1];
	ulong hash = 14695981039346656037;
	foreach (c : folder)
	{
		if (c >= 'A' && c <= 'Z') c += 32;
		if (c == '/') c = '\\';
		hash = (hash ^ c) * 1099511628211;
	}
	return hash;
}

// Takes ownership for this folder. If another Almanac already has it, wakes it (when requested) and returns an empty mutex
fn SingleInstance take_instance(String folder, bool wake_existing) => @pool()
{
	ulong h = folder_hash(folder);
	uint message = register_message(string::tformat("Almanac.Show.%016x", h).to_temp_wstring()!!);
	void* mutex = create_mutex(null, 0, string::tformat(`Local\Almanac-%016x`, h).to_temp_wstring()!!);
	if (mutex && get_last_error() == 183) // ERROR_ALREADY_EXISTS
	{
		close_handle(mutex);
		if (wake_existing)
		{
			WString name = "Almanac".to_temp_wstring()!!;
			Window other = null;
			while ((other = find_window_ex(null, other, name, null)) != null)
			{
				uint pid;
				window_process(other, &pid);
				if (pid != 0) allow_foreground(pid);
				post_message(other, message, 0, 0);
			}
		}
		return {};
	}
	return { .mutex = mutex, .show_message = message };
}

fn void release_instance(SingleInstance* instance)
{
	if (instance.mutex) close_handle(instance.mutex);
	*instance = {};
}

fn uint register_taskbar_message() => @pool()
{
	return register_message("TaskbarCreated".to_temp_wstring()!!);
}

// Handles one message. NOT_FOUND when there is none, false when the program should end
fn bool? next_message()
{
	Win32_MSG message;
	if (!win32::peekMessageW(&message, null, 0, 0, 1)) return NOT_FOUND~;
	if (message.message == win32::WM_QUIT) return false;
	win32::translateMessage(&message);
	win32::dispatchMessage(&message);
	return true;
}

// Sleeps until there is a message, or until the time is over. True if the handle was signaled
fn bool wait(void* handle, uint milliseconds)
{
	const uint ALL_INPUT = 0x04FF;
	const uint ALSO_OLD_INPUT = 4;
	return wait_messages(handle ? 1 : 0, &handle, milliseconds, ALL_INPUT, ALSO_OLD_INPUT) == 0 && handle != null;
}

fn void unwatch(void* handle)
{
	if (handle) close_change(handle);
}

fn void place_candidates(Window window, Box caret, float scale) // Where the list of an input method appears
{
	if (caret.height == 0) return;
	void* context = imm_get_context(window);
	if (!context) return;
	Composition place = { .style = 2, .at = { (int)(caret.x * scale), (int)(caret.y * scale) } };
	imm_set_composition(context, &place);
	imm_release_context(window, context);
}
