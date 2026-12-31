// What belongs to this PC and not to the entries: %APPDATA%\Almanac\settings.json.
module almanac::settings;
import almanac::data, almanac::json, std::io, std::collections::list;

struct Settings
{
	String folder;
	String pc;
	String view;
	String theme;        // "", "light", "dark", or a built-in theme ("nord", "catppuccin-mocha", ...)
	String accent;       // "", or a Tint name ("blue", "green", ...)
	String backdrop;     // "", "acrylic", "mica", "mica-alt", "glass", or "none"
	String opacity;      // "", "90", "75", "60", or "45"
	String text_color;   // "", "white", "snow", "cream", "slate", "charcoal", "black", "accent", "mint", or "amber"
	String animation;    // "", "on", or "off"
	String transparency; // "", "on", or "off"
	int[4] window; // Left, top, width and height in physical pixels. No width: not known yet
	bool is_maximized;
	bool holidays_us;
	bool holidays_mx;
	List{String} hidden; // Calendars
}

fn void Settings.free(&self)
{
	foreach (text : (String*[]) { &self.folder, &self.pc, &self.view, &self.theme, &self.accent, &self.backdrop, &self.opacity, &self.text_color, &self.animation, &self.transparency }) data::set_text(text, "");
	foreach (&id : self.hidden) id.free(mem);
	self.hidden.free();
	*self = {};
}

fn bool Settings.is_hidden(&self, String id)
{
	foreach (hidden : self.hidden) if (hidden == id) return true;
	return false;
}

fn void Settings.toggle(&self, String id)
{
	foreach (i, &hidden : self.hidden)
	{
		if (*hidden != id) continue;
		hidden.free(mem);
		self.hidden.remove_at(i);
		return;
	}
	self.hidden.push(id.copy(mem));
}

fn void Settings.read(&self, String text) // Whatever is missing or damaged keeps its value
{
	if (!self.hidden.is_initialized()) self.hidden.init(mem);
	@pool()
	{
		self.read_members(text)!!;
	};
}

fn void? Settings.read_members(&self, String text)
{
	json::Reader reader = { .text = text };
	if (catch reader.expect('{')) return;
	bool first = true;
	while (true)
	{
		json::Member? member = reader.next(first);
		if (catch member) return;
		first = false;
		String? value = json::read_string(tmem, member.value);
		switch (member.key)
		{
			case "folder": if (try value) data::set_text(&self.folder, value);
			case "pc": if (try value) data::set_text(&self.pc, value);
			case "view": if (try value) data::set_text(&self.view, value);
			case "theme": if (try value) data::set_text(&self.theme, value);
			case "accent": if (try value) data::set_text(&self.accent, value);
			case "backdrop": if (try value) data::set_text(&self.backdrop, value);
			case "opacity": if (try value) data::set_text(&self.opacity, value);
			case "text_color": if (try value) data::set_text(&self.text_color, value);
			case "animation": if (try value) data::set_text(&self.animation, value);
			case "transparency": if (try value) data::set_text(&self.transparency, value);
			case "maximized": self.is_maximized = member.value == "true";
			case "holidays_us": self.holidays_us = member.value == "true";
			case "holidays_mx": self.holidays_mx = member.value == "true";
			case "window":
				String[] numbers = member.value.trim("[] ").tsplit(",");
				if (numbers.len != 4) break;
				int[4] window;
				bool is_good = true;
				foreach (i, number : numbers)
				{
					int? n = number.trim().to_int();
					if (try n) { window[i] = n; } else { is_good = false; }
				}
				if (is_good) self.window = window;
			case "hidden":
				foreach (part : member.value.trim("[] ").tsplit(","))
				{
					String? id = json::read_string(tmem, part.trim());
					if (try id) if (!self.is_hidden(id)) self.hidden.push(id.copy(mem));
				}
		}
	}
}

fn String Settings.write(&self) // Temporary
{
	DString out;
	out.tinit();
	String[10] names = { "folder", "pc", "view", "theme", "accent", "backdrop", "opacity", "text_color", "animation", "transparency" };
	String[10] values = { self.folder, self.pc, self.view, self.theme, self.accent, self.backdrop, self.opacity, self.text_color, self.animation, self.transparency };
	foreach (i, name : names)
	{
		out.appendf("%s  \"%s\": ", i == 0 ? "{\n" : ",\n", name);
		json::write_string(&out, values[i]);
	}
	out.appendf(",\n  \"window\": [%d, %d, %d, %d],\n  \"maximized\": %s,\n  \"holidays_us\": %s,\n  \"holidays_mx\": %s,\n  \"hidden\": [",
		self.window[0], self.window[1], self.window[2], self.window[3], self.is_maximized, self.holidays_us, self.holidays_mx);
	foreach (i, id : self.hidden)
	{
		if (i > 0) out.append_string(", ");
		json::write_string(&out, id);
	}
	out.append_string("]\n}\n");
	return out.str_view();
}
