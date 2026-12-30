// An appointment, a to-do or a calendar, and the line of text that it is in a file. docs/files.md describes the format.
module almanac::data;
import almanac::dates, almanac::json;

excuse { UNREADABLE }

enum Kind : (String file)
{
	EVENT    { "events.jsonl" },
	TODO     { "todos.jsonl" },
	CALENDAR { "calendars.jsonl" },
}

const int NO_DAY = int::min;
const int NO_REMINDER = -1;
const String BY_HAND = "hand"; // The name for changes that no PC has counted

struct Count
{
	String pc;
	int changes;
}

// Owns its texts. Empty texts are missing ones
struct Entry
{
	Kind kind;
	String id;
	String title;    // The name of a calendar
	String calendar; // The id of one, for events
	String color;    // For calendars
	String place;
	String notes;
	String repeat;   // daily, weekly, monthly or yearly
	String of;       // The id of a repeating event, if this is one changed or skipped occurrence
	String extra;    // Members that this version does not know, as they were, each with a comma behind it
	long start;      // For events
	long end;        // The first minute after it
	bool all_day;
	int until;       // The last day on which a repeating event may begin
	int on;          // The original day of a changed or skipped occurrence
	int due;
	int done;
	int deleted;
	int remind;      // Minutes before the start
	Count[] v;       // How often each PC has changed it, in the order of their names
	bool has_new_id; // The line had none
	bool is_by_hand; // The line was changed by hand, so its file does not have this version yet
}

fn Entry new_entry(Kind kind, String title) => {
	.kind = kind, .title = copy_text(title), .until = NO_DAY, .on = NO_DAY, .due = NO_DAY, .done = NO_DAY, .deleted = NO_DAY,
	.remind = NO_REMINDER };

fn void free_text(String* text) @local
{
	if (text.len > 0) text.free(mem);
	*text = "";
}

fn void set_text(String* field, String text)
{
	String copy = text.len > 0 ? text.copy(mem) : ""; // First, as it may be a part of the old one
	free_text(field);
	*field = copy;
}

fn void Entry.free(&self)
{
	foreach (field : (String*[]) { &self.id, &self.title, &self.calendar, &self.color, &self.place, &self.notes, &self.repeat,
	                               &self.of, &self.extra }) free_text(field);
	foreach (&count : self.v) free_text(&count.pc);
	if (self.v.len > 0) mem::free(self.v.ptr);
	self.v = {};
}

fn String copy_text(String text) @local => text.len > 0 ? text.copy(mem) : "";

fn Entry Entry.copy(&self)
{
	Entry copy = *self;
	copy.id = copy_text(self.id);
	copy.title = copy_text(self.title);
	copy.calendar = copy_text(self.calendar);
	copy.color = copy_text(self.color);
	copy.place = copy_text(self.place);
	copy.notes = copy_text(self.notes);
	copy.repeat = copy_text(self.repeat);
	copy.of = copy_text(self.of);
	copy.extra = copy_text(self.extra);
	copy.v = {};
	foreach (count : self.v) copy.count(count.pc, count.changes);
	return copy;
}

fn int Entry.changes_of(&self, String pc)
{
	foreach (count : self.v) if (count.pc == pc) return count.changes;
	return 0;
}

fn void Entry.count(&self, String pc, int changes) // Sets how often this PC has changed it
{
	sz at;
	while (at < self.v.len && self.v[at].pc.compare_to(pc) < 0) at++;
	if (at < self.v.len && self.v[at].pc == pc)
	{
		self.v[at].changes = changes;
		return;
	}
	Count[] all = mem::new_array(Count, self.v.len + 1);
	foreach (i, count : self.v) all[i < at ? i : i + 1] = count;
	all[at] = { pc.copy(mem), changes };
	if (self.v.len > 0) mem::free(self.v.ptr);
	self.v = all;
}

fn void Entry.touch(&self, String pc) => self.count(pc, self.changes_of(pc) + 1);

enum Order
{
	SAME,
	OLDER, // The first one is
	NEWER,
	BOTH,  // Both were changed since they were the same
}

fn Order compare(Entry* a, Entry* b)
{
	bool a_more;
	bool b_more;
	foreach (count : a.v) if (count.changes > b.changes_of(count.pc)) a_more = true;
	foreach (count : b.v) if (count.changes > a.changes_of(count.pc)) b_more = true;
	if (a_more && b_more) return BOTH;
	if (a_more) return NEWER;
	if (b_more) return OLDER;
	return a.has_same_content(b) ? SAME : BOTH;
}

fn bool Entry.has_same_content(&self, Entry* other) => @pool()
{
	DString a;
	DString b;
	a.tinit();
	b.tinit();
	write_content(&a, self);
	write_content(&b, other);
	return a.str_view() == b.str_view();
}

// ---- Writing

fn void write_member(DString* out, String key, String text) @local
{
	if (text.len == 0) return;
	out.appendf(`"%s":`, key);
	json::write_string(out, text);
	out.append_char(',');
}

fn void write_day_member(DString* out, String key, int day) @local
{
	if (day == NO_DAY) return;
	out.appendf(`"%s":"`, key);
	dates::write_day(out, day);
	out.append_string(`",`);
}

fn void write_moment_member(DString* out, String key, long moment) @local
{
	out.appendf(`"%s":"`, key);
	dates::write_moment(out, moment);
	out.append_string(`",`);
}

fn void write_content(DString* out, Entry* e) @local // Everything but `v` and `sum`
{
	write_member(out, "id", e.id);
	write_member(out, "title", e.title);
	if (e.kind == EVENT && e.deleted == NO_DAY)
	{
		if (e.all_day)
		{
			write_day_member(out, "start", dates::day_in(e.start));
			write_day_member(out, "end", dates::day_in(e.end - 1)); // The last day, as people say it
		}
		else
		{
			write_moment_member(out, "start", e.start);
			write_moment_member(out, "end", e.end);
		}
	}
	write_day_member(out, "due", e.due);
	write_day_member(out, "done", e.done);
	write_member(out, "calendar", e.calendar);
	write_member(out, "color", e.color);
	write_member(out, "place", e.place);
	write_member(out, "notes", e.notes);
	write_member(out, "repeat", e.repeat);
	write_day_member(out, "until", e.until);
	write_member(out, "of", e.of);
	write_day_member(out, "on", e.on);
	if (e.remind != NO_REMINDER) out.appendf(`"remind":%d,`, e.remind);
	write_day_member(out, "deleted", e.deleted);
	out.append_string(e.extra);
}

fn uint checksum(String text) @local // FNV-1a
{
	uint hash = 2166136261;
	foreach (c : text) hash = (hash ^ c) * 16777619;
	return hash;
}

fn void write_entry(DString* out, Entry* e) // One line, with its end
{
	sz start = out.len() + 1;
	out.append_char('{');
	write_content(out, e);
	uint sum = checksum(out.str_view()[start..]);
	out.append_string(`"v":{`);
	foreach (i, count : e.v)
	{
		if (i > 0) out.append_char(',');
		json::write_string(out, count.pc);
		out.appendf(":%d", count.changes);
	}
	out.appendf("},\"sum\":\"%08x\"}\n", sum);
}

// ---- Reading

fn void? read_text(String* field, String raw) @local
{
	String text = json::read_string(mem, raw)!;
	set_text(field, text);
	text.free(mem);
}

fn int? read_day(String raw) @local
{
	if (raw.len != 12 || raw[0] != '"') return UNREADABLE~;
	return dates::parse_day(raw[1:10]);
}

fn void? read_counts(Entry* e, String raw) @local
{
	json::Reader r = { .text = raw };
	r.expect('{')!;
	bool first = true;
	while (true)
	{
		json::Member? member = r.next(first);
		if (catch err = member)
		{
			if (err == NOT_FOUND) return;
			return err~;
		}
		first = false;
		String pc = json::read_string(mem, member.value.len > 0 ? raw_key(raw, member.key) : "")!;
		defer pc.free(mem);
		int changes = member.value.to_int()!;
		if (pc.len == 0 || changes < 1) return UNREADABLE~;
		e.count(pc, changes);
	}
}

// The key with its quotes, which stand around it in the text it is a part of
fn String raw_key(String text, String key) @local => (String)(key.ptr - 1)[:key.len + 2];

const String ID_LETTERS = "0123456789abcdefghjkmnpqrstvwxyz";

fn String make_id(ulong number) // The caller owns it
{
	char[10] id;
	foreach (&c : id)
	{
		*c = ID_LETTERS[(sz)(number & 31)];
		number >>= 5;
	}
	return ((String)&id).copy(mem);
}

fn ulong hash_of(Entry* e, ulong salt)
{
	DString content;
	content.init(mem);
	defer content.free();
	write_content(&content, e);
	ulong hash = 14695981039346656037 + salt;
	foreach (c : content.str_view()) hash = (hash ^ c) * 1099511628211;
	return hash ^ (hash >> 29);
}

fn String exception_id(String parent_id, int on_day) // The caller owns it
{
	ulong hash = 14695981039346656037;
	foreach (c : parent_id) hash = (hash ^ c) * 1099511628211;
	hash = (hash ^ ':') * 1099511628211;
	for (int i = 0; i < 4; i++) hash = (hash ^ (ulong)((on_day >> (i * 8)) & 0xFF)) * 1099511628211;
	return make_id(hash ^ (hash >> 29));
}

fn Entry? read_entry(Kind kind, String line)
{
	Entry e = new_entry(kind, "");
	defer catch e.free();
	if (!json::is_utf8(line)) return UNREADABLE~;

	json::Reader r = { .text = line };
	r.expect('{')!;
	String start;
	String end;
	String sum;
	DString extra;
	extra.init(mem);
	defer extra.free();
	bool first = true;
	while (true)
	{
		json::Member? found = r.next(first);
		if (catch err = found)
		{
			if (err == NOT_FOUND) break;
			return err~;
		}
		first = false;
		String value = found.value;
		switch (found.key)
		{
			case "id": read_text(&e.id, value)!;
			case "title": read_text(&e.title, value)!;
			case "calendar": read_text(&e.calendar, value)!;
			case "color": read_text(&e.color, value)!;
			case "place": read_text(&e.place, value)!;
			case "notes": read_text(&e.notes, value)!;
			case "repeat": read_text(&e.repeat, value)!;
			case "of": read_text(&e.of, value)!;
			case "start": start = value;
			case "end": end = value;
			case "until": e.until = read_day(value)!;
			case "on": e.on = read_day(value)!;
			case "due": e.due = read_day(value)!;
			case "done": e.done = read_day(value)!;
			case "deleted": e.deleted = read_day(value)!;
			case "remind":
				e.remind = value.to_int()!;
				if (e.remind < 0) return UNREADABLE~;
			case "v": read_counts(&e, value)!;
			case "sum": sum = value;
			default: extra.appendf(`"%s":%s,`, found.key, value);
		}
	}
	if (!r.is_at_end()) return UNREADABLE~;
	set_text(&e.extra, extra.str_view());
	if (e.deleted == NO_DAY)
	{
		if (e.title.len == 0) return UNREADABLE~;
		if (kind == EVENT) read_time(&e, start, end)!;
		switch (e.repeat)
		{
			case "":
			case "daily":
			case "weekly":
			case "monthly":
			case "yearly": break;
			default: return UNREADABLE~; // Shown as if it were once, it would be wrong
		}
		if ((e.of.len > 0) != (e.on != NO_DAY)) return UNREADABLE~;
		if (e.of.len > 0 && e.repeat.len > 0) return UNREADABLE~;
	}
	else if (e.id.len == 0)
	{
		return UNREADABLE~;
	}

	if (e.id.len == 0)
	{
		e.has_new_id = true;
		e.id = make_id(hash_of(&e, (ulong)kind.ordinal));
	}
	DString content;
	content.init(mem);
	defer content.free();
	write_content(&content, &e);
	uint real = checksum(content.str_view());
	bool matches;
	if (sum.len == 10) matches = (sum[1:8].to_uint(16) ?? ~real) == real;
	if (!matches)
	{
		e.touch(BY_HAND);
		e.is_by_hand = true;
	}
	return e;
}

fn void? read_time(Entry* e, String start, String end) @local
{
	if (start.len < 2 || start[0] != '"') return UNREADABLE~;
	start = start[1:start.len - 2];
	end = end.len >= 2 && end[0] == '"' ? end[1:end.len - 2] : "";
	if (start.len == 10)
	{
		int day = dates::parse_day(start)!;
		int last = end.len > 0 ? dates::parse_day(end)! : day;
		e.all_day = true;
		e.start = dates::moment_of(day, 0);
		e.end = dates::moment_of(last + 1, 0);
	}
	else
	{
		e.start = dates::parse_moment(start)!;
		e.end = end.len > 0 ? dates::parse_moment(end)! : e.start + 60;
	}
	if (e.end < e.start) return UNREADABLE~;
}
