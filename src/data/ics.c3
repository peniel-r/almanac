// Imports iCalendar (.ics) files into a Store. Importing the same file twice does not duplicate entries, and
// ImportReport tells the user what could not be taken over (such as unsupported repeating rules or time zones).
module almanac::data;
import almanac::dates, std::collections::list, std::io;

struct ImportReport
{
	int added;
	int updated;
	int unchanged;
	int unsupported_repeat;
	int stripped_timezone;
	int unreadable;
}

fn String ImportReport.summary(&self) // Temporary
{
	DString out;
	out.tinit();
	if (self.added > 0 || self.updated > 0)
	{
		if (self.added > 0) out.appendf("Imported %d %s", self.added, self.added == 1 ? "entry" : "entries");
		if (self.updated > 0)
		{
			if (out.len() > 0) out.append_string(", ");
			out.appendf("updated %d", self.updated);
		}
		if (self.unchanged > 0) out.appendf(" (%d already present)", self.unchanged);
		out.append_char('.');
	}
	else if (self.unchanged > 0)
	{
		out.appendf("All %d %s already present.", self.unchanged, self.unchanged == 1 ? "entry was" : "entries were");
	}
	else
	{
		out.append_string("No entries found.");
	}
	if (self.unsupported_repeat > 0)
	{
		out.appendf(" %d repeating %s could not be taken over completely.",
			self.unsupported_repeat, self.unsupported_repeat == 1 ? "rule" : "rules");
	}
	if (self.stripped_timezone > 0) out.append_string(" Time zones were dropped (times kept as written).");
	if (self.unreadable > 0) out.appendf(" %d %s could not be read.", self.unreadable, self.unreadable == 1 ? "entry" : "entries");
	return out.str_view();
}

struct IcsEvent @local
{
	Kind kind;
	String uid;
	Entry entry;
	bool has_start;
	bool has_end;
	int duration_minutes;
	bool has_recurrence_id;
	int recurrence_day;
	bool is_cancelled;
	List{int} exdates;
}

fn void IcsEvent.free(&self)
{
	if (self.uid.len > 0) self.uid.free(mem);
	self.entry.free();
	self.exdates.free();
}

fn String ics_id(Kind kind, String uid) @local // Caller owns it
{
	ulong hash = 14695981039346656037;
	String tag = kind == EVENT ? "ics:e:" : "ics:t:";
	foreach (c : tag) hash = (hash ^ c) * 1099511628211;
	foreach (c : uid) hash = (hash ^ c) * 1099511628211;
	return make_id(hash ^ (hash >> 29));
}

fn String unescape_ics(String text) @local // Temporary
{
	DString out;
	out.tinit();
	for (sz i = 0; i < text.len; i++)
	{
		if (text[i] == '\\' && i + 1 < text.len)
		{
			char next = text[++i];
			switch (next)
			{
				case 'n':
				case 'N': out.append_char('\n');
				case ',': out.append_char(',');
				case ';': out.append_char(';');
				case '\\': out.append_char('\\');
				default:
					out.append_char('\\');
					out.append_char(next);
			}
		}
		else
		{
			out.append_char(text[i]);
		}
	}
	return out.str_view();
}

fn bool parse_ics_time(String params, String value, long* moment, bool* all_day, bool* had_tz) @local
{
	value = value.trim();
	if (value.len < 8) return false;
	if (params.contains("TZID=")) *had_tz = true;
	int? year = value[:4].to_int();
	int? month = value[4:2].to_int();
	int? day = value[6:2].to_int();
	if (catch year) return false;
	if (catch month) return false;
	if (catch day) return false;
	if (year < 1 || month < 1 || month > 12 || day < 1 || day > dates::days_in_month(year, month)) return false;
	int d = dates::day_of(year, month, day);
	if (value.len == 8 || params.contains("VALUE=DATE"))
	{
		*all_day = true;
		*moment = dates::moment_of(d, 0);
		return true;
	}
	if (value.len < 13 || (value[8] != 'T' && value[8] != 't')) return false;
	int? hour = value[9:2].to_int();
	int? minute = value[11:2].to_int();
	if (catch hour) return false;
	if (catch minute) return false;
	if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return false;
	if (value[value.len - 1] == 'Z' || value[value.len - 1] == 'z') *had_tz = true;
	*all_day = false;
	*moment = dates::moment_of(d, hour * 60 + minute);
	return true;
}

// Parses ISO 8601 duration such as PT1H30M, P1D, -PT15M into signed minutes
fn bool parse_ics_duration(String raw, int* minutes) @local
{
	raw = raw.trim();
	if (raw.len < 2) return false;
	int sign = 1;
	sz at = 0;
	if (raw[at] == '-') { sign = -1; at++; }
	else if (raw[at] == '+') { at++; }
	if (at >= raw.len || raw[at] != 'P') return false;
	at++;
	bool in_time = false;
	int total = 0;
	bool has_part = false;
	while (at < raw.len)
	{
		if (raw[at] == 'T')
		{
			in_time = true;
			at++;
			continue;
		}
		sz start = at;
		while (at < raw.len && raw[at] >= '0' && raw[at] <= '9') at++;
		if (at == start || at >= raw.len) return false;
		int? num = raw[start:at - start].to_int();
		if (catch num) return false;
		char unit = raw[at++];
		has_part = true;
		switch (unit)
		{
			case 'W': total += num * 7 * (int)dates::DAY_MINUTES;
			case 'D': total += num * (int)dates::DAY_MINUTES;
			case 'H': total += num * 60;
			case 'M': total += in_time ? num : num * 30 * (int)dates::DAY_MINUTES;
			case 'S': if (num >= 30) total += 1;
			default: return false;
		}
	}
	if (!has_part) return false;
	*minutes = sign * total;
	return true;
}

fn void parse_rrule(IcsEvent* ev, String value, ImportReport* report) @local
{
	String freq;
	int interval = 1;
	int count = 0;
	int until = NO_DAY;
	bool unsupported = false;
	foreach (part : value.tsplit(";"))
	{
		sz? eq = part.index_of_char('=');
		if (catch eq) continue;
		String k = part[:eq].trim();
		String v = part[eq + 1..].trim();
		switch (k)
		{
			case "FREQ": freq = v;
			case "INTERVAL":
				int? n = v.to_int();
				if (try n && n >= 1) { interval = n; } else { unsupported = true; }
			case "COUNT":
				int? n = v.to_int();
				if (try n && n >= 1) { count = n; } else { unsupported = true; }
			case "UNTIL":
				long m;
				bool ad;
				bool tz;
				if (parse_ics_time("", v, &m, &ad, &tz)) until = dates::day_in(m);
			case "WKST": break;
			default: unsupported = true; // BYDAY, BYMONTHDAY, BYSETPOS, etc.
		}
	}
	String mapped;
	switch (freq)
	{
		case "DAILY": mapped = "daily";
		case "WEEKLY": mapped = "weekly";
		case "MONTHLY": mapped = "monthly";
		case "YEARLY": mapped = "yearly";
		default: unsupported = true;
	}
	if (interval > 1)
	{
		unsupported = true;
		mapped = "";
	}
	if (mapped.len > 0)
	{
		set_text(&ev.entry.repeat, mapped);
		if (until != NO_DAY)
		{
			ev.entry.until = until;
		}
		else if (count > 0 && ev.has_start)
		{
			int first = dates::day_in(ev.entry.start);
			if (mapped == "daily") ev.entry.until = first + (count - 1);
			if (mapped == "weekly") ev.entry.until = first + (count - 1) * 7;
			if (mapped == "monthly") ev.entry.until = dates::add_months(first, count - 1);
			if (mapped == "yearly") ev.entry.until = dates::add_months(first, (count - 1) * 12);
		}
	}
	if (unsupported) report.unsupported_repeat++;
}

fn void unfold_lines(List{String}* out, String text) @local // Strings allocated in tmem
{
	if (text.starts_with("\xEF\xBB\xBF")) text = text[3..];
	DString current;
	current.tinit();
	bool has_current = false;
	while (text.len > 0)
	{
		sz end = text.index_of_char('\n') ?? text.len;
		String line = text[:end];
		if (line.len > 0 && line[line.len - 1] == '\r') line = line[:line.len - 1];
		text = end + 1 < text.len ? text[end + 1..] : "";
		if (line.len > 0 && (line[0] == ' ' || line[0] == '\t') && has_current)
		{
			current.append_string(line[1..]);
		}
		else
		{
			if (has_current && current.len() > 0) out.push(current.str_view().tcopy());
			current.clear();
			current.append_string(line);
			has_current = true;
		}
	}
	if (has_current && current.len() > 0) out.push(current.str_view().tcopy());
}

fn void split_property(String line, String* name, String* params, String* value) @local
{
	bool in_quotes = false;
	sz colon = line.len;
	sz semi = line.len;
	for (sz i = 0; i < line.len; i++)
	{
		char c = line[i];
		if (c == '"') { in_quotes = !in_quotes; continue; }
		if (in_quotes) continue;
		if (c == ';' && semi == line.len) semi = i;
		if (c == ':') { colon = i; break; }
	}
	if (colon == line.len)
	{
		*name = "";
		*params = "";
		*value = "";
		return;
	}
	*name = line[:semi < colon ? semi : colon].trim().to_upper_tcopy();
	*params = semi < colon ? line[semi + 1:colon - semi - 1].to_upper_tcopy() : "";
	*value = line[colon + 1..];
}

// Imports all VEVENT and VTODO items from `ics_text` into `store`, placing events in `calendar_id`
fn ImportReport? import_ics(Store* store, String ics_text, String calendar_id = "")
{
	ImportReport report;
	List{IcsEvent} parsed;
	parsed.init(mem);
	defer
	{
		foreach (&ev : parsed) ev.free();
		parsed.free();
	}

	@pool()
	{
		List{String} lines;
		lines.init(tmem);
		unfold_lines(&lines, ics_text);

		int in_component = 0; // 0 = none, 1 = VEVENT, 2 = VTODO, 3 = VALARM (inside VEVENT), 4 = other skipped
		int skip_depth = 0;
		IcsEvent cur;
		bool has_cur = false;
		bool had_tz = false;

		foreach (line : lines)
		{
			String name;
			String params;
			String value;
			split_property(line, &name, &params, &value);
			if (name.len == 0) continue;

			if (name == "BEGIN")
			{
				String comp = value.trim().to_upper_tcopy();
				if (skip_depth > 0)
				{
					skip_depth++;
					continue;
				}
				if (comp == "VEVENT" && in_component == 0)
				{
					in_component = 1;
					cur = { .kind = EVENT, .entry = new_entry(EVENT, "") };
					cur.exdates.init(mem);
					if (calendar_id.len > 0) set_text(&cur.entry.calendar, calendar_id);
					has_cur = true;
				}
				else if (comp == "VTODO" && in_component == 0)
				{
					in_component = 2;
					cur = { .kind = TODO, .entry = new_entry(TODO, "") };
					cur.exdates.init(mem);
					has_cur = true;
				}
				else if (comp == "VALARM" && in_component == 1)
				{
					in_component = 3;
				}
				else if (comp != "VCALENDAR")
				{
					skip_depth = 1;
				}
				continue;
			}
			if (name == "END")
			{
				String comp = value.trim().to_upper_tcopy();
				if (skip_depth > 0)
				{
					skip_depth--;
					continue;
				}
				if (comp == "VALARM" && in_component == 3)
				{
					in_component = 1;
					continue;
				}
				if ((comp == "VEVENT" && in_component == 1) || (comp == "VTODO" && in_component == 2))
				{
					in_component = 0;
					if (has_cur)
					{
						if (cur.entry.title.len == 0) set_text(&cur.entry.title, "Untitled");
						if (cur.kind == EVENT && !cur.has_start)
						{
							report.unreadable++;
							cur.free();
						}
						else
						{
							if (cur.kind == EVENT && !cur.has_end)
							{
								if (cur.duration_minutes > 0)
								{
									cur.entry.end = cur.entry.start + cur.duration_minutes;
								}
								else
								{
									cur.entry.end = cur.entry.all_day ? cur.entry.start + dates::DAY_MINUTES : cur.entry.start + 60;
								}
							}
							if (cur.kind == EVENT && cur.entry.end < cur.entry.start)
							{
								cur.entry.end = cur.entry.all_day ? cur.entry.start + dates::DAY_MINUTES : cur.entry.start + 60;
							}
							parsed.push(cur);
						}
						cur = {};
						has_cur = false;
					}
				}
				continue;
			}
			if (skip_depth > 0 || !has_cur) continue;

			if (in_component == 3) // VALARM
			{
				if (name == "TRIGGER")
				{
					int mins;
					if (parse_ics_duration(value, &mins) && mins <= 0)
					{
						int remind = -mins;
						if (cur.entry.remind == NO_REMINDER || remind < cur.entry.remind) cur.entry.remind = remind;
					}
				}
				continue;
			}

			switch (name)
			{
				case "UID": set_text(&cur.uid, value.trim());
				case "SUMMARY": set_text(&cur.entry.title, unescape_ics(value));
				case "LOCATION": set_text(&cur.entry.place, unescape_ics(value));
				case "DESCRIPTION": set_text(&cur.entry.notes, unescape_ics(value));
				case "STATUS":
					String st = value.trim().to_upper_tcopy();
					if (st == "CANCELLED") cur.is_cancelled = true;
					if (cur.kind == TODO && st == "COMPLETED" && cur.entry.done == NO_DAY) cur.entry.done = store.today;
				case "DTSTART":
					long m;
					bool ad;
					if (parse_ics_time(params, value, &m, &ad, &had_tz))
					{
						cur.entry.start = m;
						cur.entry.all_day = ad;
						cur.has_start = true;
					}
				case "DTEND":
					long m;
					bool ad;
					if (parse_ics_time(params, value, &m, &ad, &had_tz))
					{
						cur.entry.end = m;
						cur.has_end = true;
					}
				case "DURATION":
					int mins;
					if (parse_ics_duration(value, &mins) && mins > 0) cur.duration_minutes = mins;
				case "DUE":
					long m;
					bool ad;
					if (cur.kind == TODO && parse_ics_time(params, value, &m, &ad, &had_tz)) cur.entry.due = dates::day_in(m);
				case "COMPLETED":
					long m;
					bool ad;
					if (cur.kind == TODO && parse_ics_time(params, value, &m, &ad, &had_tz)) cur.entry.done = dates::day_in(m);
				case "RRULE":
					if (cur.kind == EVENT) parse_rrule(&cur, value, &report);
				case "RECURRENCE-ID":
					long m;
					bool ad;
					if (cur.kind == EVENT && parse_ics_time(params, value, &m, &ad, &had_tz))
					{
						cur.has_recurrence_id = true;
						cur.recurrence_day = dates::day_in(m);
					}
				case "EXDATE":
					if (cur.kind == EVENT)
					{
						foreach (part : value.tsplit(","))
						{
							long m;
							bool ad;
							if (parse_ics_time(params, part, &m, &ad, &had_tz)) cur.exdates.push(dates::day_in(m));
						}
					}
			}
		}
		if (has_cur) cur.free();
		if (had_tz) report.stripped_timezone++;
	};

	// Pass 1: regular events, repeating parents, and to-dos
	foreach (&ev : parsed)
	{
		if (ev.has_recurrence_id) continue;
		if (ev.is_cancelled) continue;
		String id = ev.uid.len > 0 ? ics_id(ev.kind, ev.uid) : make_id(hash_of(&ev.entry, (ulong)ev.kind.ordinal));
		set_text(&ev.entry.id, id);
		id.free(mem);
		Entry* existing = store.find_any(ev.kind, ev.entry.id);
		if (existing && existing.deleted == NO_DAY && existing.has_same_content(&ev.entry))
		{
			report.unchanged++;
		}
		else
		{
			Entry to_save = ev.entry.copy();
			if (existing) foreach (count : existing.v) to_save.count(count.pc, count.changes);
			store.put(to_save)!;
			if (existing && existing.deleted == NO_DAY) { report.updated++; } else { report.added++; }
		}
		foreach (ex_day : ev.exdates)
		{
			String ex_id = exception_id(ev.entry.id, ex_day);
			Entry* ex_existing = store.find_any(EVENT, ex_id);
			ex_id.free(mem);
			if (ex_existing && ex_existing.deleted != NO_DAY && ex_existing.of == ev.entry.id && ex_existing.on == ex_day) continue;
			store.skip_occurrence(ev.entry.id, ex_day)!;
		}
	}

	// Pass 2: single-occurrence overrides (RECURRENCE-ID)
	foreach (&ev : parsed)
	{
		if (!ev.has_recurrence_id || ev.kind != EVENT || ev.uid.len == 0) continue;
		String parent_id = ics_id(EVENT, ev.uid);
		defer parent_id.free(mem);
		if (ev.is_cancelled)
		{
			String ex_id = exception_id(parent_id, ev.recurrence_day);
			Entry* ex_existing = store.find_any(EVENT, ex_id);
			ex_id.free(mem);
			if (ex_existing && ex_existing.deleted != NO_DAY)
			{
				report.unchanged++;
			}
			else
			{
				store.skip_occurrence(parent_id, ev.recurrence_day)!;
				report.added++;
			}
			continue;
		}
		String ex_id = exception_id(parent_id, ev.recurrence_day);
		set_text(&ev.entry.id, ex_id);
		set_text(&ev.entry.of, parent_id);
		ev.entry.on = ev.recurrence_day;
		set_text(&ev.entry.repeat, "");
		ev.entry.until = NO_DAY;
		Entry* existing = store.find_any(EVENT, ex_id);
		ex_id.free(mem);
		if (existing && existing.deleted == NO_DAY && existing.has_same_content(&ev.entry))
		{
			report.unchanged++;
		}
		else
		{
			store.put_occurrence(ev.entry.copy(), parent_id, ev.recurrence_day)!;
			if (existing && existing.deleted == NO_DAY) { report.updated++; } else { report.added++; }
		}
	}

	return report;
}
