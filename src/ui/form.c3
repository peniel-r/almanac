// What the user types into the fields of an entry, and the entry that comes out.
module almanac::form;
import almanac::data, almanac::dates, almanac::edit;

enum Field { TITLE, START_DAY, START_TIME, END_DAY, END_TIME, UNTIL, DUE, PLACE, NOTES, ADD, PC_NAME }

const sz FIELDS = Field::len;
const String[7] WEEKDAYS = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" };
const String[12] MONTHS = {
	"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };

fn String day_text(int day) // Temporary
{
	if (day == data::NO_DAY) return "";
	DString text;
	text.tinit();
	dates::write_day(&text, day);
	return text.str_view();
}

fn String time_text(int minute) => string::tformat("%02d:%02d", minute / 60, minute % 60); // Temporary

// 2026-12-30, 12-30, today, tomorrow, or the start of a weekday
fn int? read_day(String text, int today) => @pool()
{
	text = text.trim().to_lower_tcopy();
	if (text == "today") return today;
	if (text == "tomorrow") return today + 1;
	if (text.len >= 3) foreach (int i, name : WEEKDAYS)
	{
		if (name.to_lower_tcopy().starts_with(text)) return today + (i - dates::weekday(today) + 7) % 7;
	}
	if (text.len == 5) text = string::tformat("%04d-%s", dates::date_of(today).year, text);
	return dates::parse_day(text);
}

fn int? read_time(String text) => @pool() // 9, 930, 9:30 or 09:30
{
	text = text.trim();
	if (text.len == 0) return dates::NOT_A_DATE~;
	String digits = text.treplace(":", "").treplace(".", "");
	bool has_minutes = digits.len > 2;
	if (digits.len > 4 || (digits.len < text.len && !has_minutes)) return dates::NOT_A_DATE~;
	foreach (c : digits) if (c < '0' || c > '9') return dates::NOT_A_DATE~;
	int number = digits.to_int()!;
	int minute = has_minutes ? number / 100 * 60 + number % 100 : number * 60;
	if ((long)minute >= dates::DAY_MINUTES || (has_minutes && number % 100 > 59)) return dates::NOT_A_DATE~;
	return minute;
}

fn void fill(Edit* fields, Entry* e) // An array of FIELDS
{
	fields[Field.TITLE.ordinal].init(e.title);
	fields[Field.PLACE.ordinal].init(e.place);
	fields[Field.NOTES.ordinal].init(e.notes, true);
	@pool()
	{
		fields[Field.DUE.ordinal].init(day_text(e.due));
		fields[Field.UNTIL.ordinal].init(day_text(e.until));
		// The end of a whole day is midnight of the next one, but nobody says it like that
		fields[Field.START_DAY.ordinal].init(day_text(dates::day_in(e.start)));
		fields[Field.END_DAY.ordinal].init(day_text(dates::day_in(e.all_day ? e.end - 1 : e.end)));
		fields[Field.START_TIME.ordinal].init(e.all_day ? "09:00" : time_text(dates::minute_in(e.start)));
		fields[Field.END_TIME.ordinal].init(e.all_day ? "10:00" : time_text(dates::minute_in(e.end)));
	};
}

struct Problem
{
	String text; // Empty if there is none
	Field field;
}

// Puts what the fields say into the entry. With a problem, the entry is only partly changed
fn Problem read(Edit* fields, Entry* e, int today)
{
	String title = fields[Field.TITLE.ordinal].str().trim();
	if (title.len == 0) return { "It needs a title.", TITLE };
	data::set_text(&e.title, title);
	data::set_text(&e.notes, fields[Field.NOTES.ordinal].str().trim());
	const String BAD_DAY = "Write a day as 2026-12-30, today or Friday.";
	const String BAD_TIME = "Write a time as 9:30.";
	if (e.kind == TODO)
	{
		String due = fields[Field.DUE.ordinal].str().trim();
		int? day = due.len == 0 ? data::NO_DAY : read_day(due, today);
		if (catch day) return { BAD_DAY, DUE };
		e.due = day;
	}
	if (e.kind != EVENT) return {};

	data::set_text(&e.place, fields[Field.PLACE.ordinal].str().trim());
	int? first = read_day(fields[Field.START_DAY.ordinal].str(), today);
	if (catch first) return { BAD_DAY, START_DAY };
	int? last = read_day(fields[Field.END_DAY.ordinal].str(), today);
	if (catch last) return { BAD_DAY, END_DAY };
	if (e.all_day)
	{
		if (last < first) return { "It ends before it starts.", END_DAY };
		e.start = dates::moment_of(first, 0);
		e.end = dates::moment_of(last + 1, 0);
	}
	else
	{
		int? from = read_time(fields[Field.START_TIME.ordinal].str());
		if (catch from) return { BAD_TIME, START_TIME };
		int? to = read_time(fields[Field.END_TIME.ordinal].str());
		if (catch to) return { BAD_TIME, END_TIME };
		long start = dates::moment_of(first, from);
		long end = dates::moment_of(last, to);
		if (end < start) return { "It ends before it starts.", END_TIME };
		e.start = start;
		e.end = end;
	}
	String until = fields[Field.UNTIL.ordinal].str().trim();
	e.until = data::NO_DAY;
	if (e.repeat.len > 0 && until.len > 0)
	{
		int? day = read_day(until, today);
		if (catch day) return { BAD_DAY, UNTIL };
		if (day < first) return { "It stops repeating before it starts.", UNTIL };
		e.until = day;
	}
	return {};
}

// The arrow keys in a field with a day or a time. The end moves along with the start
fn bool step(Edit* fields, Field field, int by, int today) => @pool()
{
	Edit* edit = &fields[field.ordinal];
	switch (field)
	{
		case START_DAY:
		case END_DAY:
		case UNTIL:
		case DUE:
			int day = read_day(edit.str(), today) ?? today - by;
			int? end = read_day(fields[Field.END_DAY.ordinal].str(), today);
			edit.init(day_text(day + by));
			if (field == START_DAY) if (try end) fields[Field.END_DAY.ordinal].init(day_text(end + by));
			return true;
		case START_TIME:
		case END_TIME:
			int minute = read_time(edit.str()) ?? 9 * 60;
			int to = minute + by * 15;
			if (to < 0 || to >= dates::DAY_MINUTES) return true;
			edit.init(time_text(to));
			int? end = read_time(fields[Field.END_TIME.ordinal].str());
			if (field == START_TIME) if (try end)
			{
				end += by * 15;
				if (end >= 0 && end < dates::DAY_MINUTES) fields[Field.END_TIME.ordinal].init(time_text(end));
			}
			return true;
		default:
			return false;
	}
}

// For titles and screen readers. Temporary

fn String month_and_year(int day) => string::tformat("%s %d", MONTHS[dates::date_of(day).month - 1], dates::date_of(day).year);
fn String short_day(int day) => string::tformat("%s %d", MONTHS[dates::date_of(day).month - 1][:3], dates::date_of(day).day);
fn String long_day(int day) => string::tformat("%s, %s %d", WEEKDAYS[dates::weekday(day)], MONTHS[dates::date_of(day).month - 1], dates::date_of(day).day);

fn String span_text(long start, long end, bool all_day)
{
	int first = dates::day_in(start);
	int last = dates::day_in(all_day ? end - 1 : end);
	if (all_day) return first == last ? "All day" : string::tformat("%s – %s", short_day(first), short_day(last));
	String from = time_text(dates::minute_in(start));
	if (start == end) return from;
	return first == last || end - start < dates::DAY_MINUTES ? string::tformat("%s – %s", from, time_text(dates::minute_in(end)))
		: string::tformat("%s %s – %s %s", short_day(first), from, short_day(last), time_text(dates::minute_in(end)));
}

// When an event starts whose part of a later day is dragged. `days` is how far that part is from the start, and `at` where its
// upper edge is now
fn long start_of_dragged(long start, int days, long at)
{
	if (days <= 0) return at;
	return at - (dates::moment_of(dates::day_in(start) + days, 0) - start);
}
