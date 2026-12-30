// When events take place: repeating ones, those over several days, and which overlap.
module almanac::data;
import almanac::dates, std::sort, std::collections::list;

struct Moment // One occurrence of an event
{
	Entry* entry; // Of the store, valid until its next change
	long start;
	long end;
	int number;   // Of the occurrence, among those of its event that were asked for
	int column;   // From arrange
	int columns;
}

alias Moments = List{Moment};

fn void add_if_inside(Moments* out, Entry* e, long start, long from, long to) @local
{
	int number = out.len() > 0 && out.get_ref(out.len() - 1).entry == e ? out.get_ref(out.len() - 1).number + 1 : 0;
	long end = start + (e.end - e.start);
	if (start < to && (end > from || (end == start && start >= from))) out.push({ .entry = e, .start = start, .end = end, .number = number });
}

fn bool has_exception(Store* store, String parent_id, int day) @local
{
	foreach (&other : store.entries[Kind.EVENT.ordinal]) if (other.on == day && other.of == parent_id) return true;
	foreach (&other : store.deleted[Kind.EVENT.ordinal]) if (other.on == day && other.of == parent_id) return true;
	return false;
}

// What takes place on these days, the last one included, by start
fn void occurrences(Moments* out, Store* store, int from_day, int to_day)
{
	long from = dates::moment_of(from_day, 0);
	long to = dates::moment_of(to_day + 1, 0);
	bool any_exceptions;
	foreach (&e : store.entries[Kind.EVENT.ordinal]) if (e.of.len > 0) { any_exceptions = true; break; }
	if (!any_exceptions) foreach (&e : store.deleted[Kind.EVENT.ordinal]) if (e.of.len > 0) { any_exceptions = true; break; }
	foreach (&e : store.entries[Kind.EVENT.ordinal])
	{
		if (e.start >= to) continue;
		if (e.of.len > 0 && !store.find(EVENT, e.of)) continue; // Parent series was deleted
		if (e.repeat.len == 0)
		{
			add_if_inside(out, e, e.start, from, to);
			continue;
		}
		int first = dates::day_in(e.start);
		int minute = dates::minute_in(e.start);
		int length = (int)((e.end - e.start) / dates::DAY_MINUTES) + 1; // So many days before `from` it may have begun
		int earliest = from_day - length;
		int last = e.until == NO_DAY || e.until > to_day ? to_day : e.until;
		int months = e.repeat == "monthly" ? 1 : e.repeat == "yearly" ? 12 : 0;
		if (months > 0)
		{
			Date begin = dates::date_of(first);
			Date near = dates::date_of(earliest > first ? earliest : first);
			int skip = ((near.year - begin.year) * 12 + near.month - begin.month) / months - 1;
			for (int i = skip > 0 ? skip : 0; ; i++)
			{
				int day = dates::add_months(first, i * months);
				if (day > last) break;
				if (dates::date_of(day).day != begin.day) continue; // A month without a 31st, a year without February 29
				if (any_exceptions && has_exception(store, e.id, day)) continue;
				add_if_inside(out, e, dates::moment_of(day, minute), from, to);
			}
			continue;
		}
		int step = e.repeat == "weekly" ? 7 : 1;
		int day = earliest > first ? first + (earliest - first) / step * step : first;
		for (; day <= last; day += step)
		{
			if (any_exceptions && has_exception(store, e.id, day)) continue;
			add_if_inside(out, e, dates::moment_of(day, minute), from, to);
		}
	}
	sort::quicksort(out.array_view(), &by_start);
}

fn int by_start(Moment a, Moment b)
{
	if (a.start != b.start) return a.start < b.start ? -1 : 1;
	if (a.end != b.end) return a.end > b.end ? -1 : 1; // The longer one to the left
	return a.entry.id.compare_to(b.entry.id);
}

// Puts what overlaps next to each other. They must be sorted by start
fn void arrange(Moment[] moments)
{
	sz begin;
	while (begin < moments.len)
	{
		// All that hang together
		long[16] ends;
		int columns;
		long latest = moments[begin].end;
		sz end = begin;
		while (end < moments.len && (end == begin || moments[end].start < latest))
		{
			Moment* m = &moments[end];
			int column;
			while (column < columns && ends[column] > m.start) column++;
			if (column == ends.len) column--; // Then they do cover each other
			ends[column] = m.end;
			m.column = column;
			if (column == columns) columns++;
			if (m.end > latest) latest = m.end;
			end++;
		}
		foreach (&m : moments[begin:end - begin]) m.columns = columns;
		begin = end;
	}
}

struct Reminder
{
	Entry* entry;
	long at;    // When to remind
	long start; // Of the event
}

// The first one after a moment, if there is one in the next week
fn Reminder? next_reminder(Store* store, long after)
{
	Moments moments;
	moments.init(mem);
	defer moments.free();
	int today = dates::day_in(after);
	occurrences(&moments, store, today, today + 8);
	Reminder best = { .at = long::max };
	foreach (&m : moments)
	{
		if (m.entry.remind == NO_REMINDER) continue;
		long at = m.start - m.entry.remind;
		if (at > after && at < best.at) best = { m.entry, at, m.start };
	}
	if (!best.entry) return NOT_FOUND~;
	return best;
}
