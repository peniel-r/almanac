// Virtual (computed) US and Mexican holiday calendars. Entries are static so no heap memory is allocated and nothing is
// written to events.jsonl.
module almanac::data;
import almanac::dates;

const String HOLIDAY_US = "holiday:us";
const String HOLIDAY_MX = "holiday:mx";

macro Entry @holiday(String $id, String $title, String $calendar) @local
{
	return {
		.kind = EVENT, .id = $id, .title = $title, .calendar = $calendar, .all_day = true,
		.until = NO_DAY, .on = NO_DAY, .due = NO_DAY, .done = NO_DAY, .deleted = NO_DAY, .remind = NO_REMINDER
	};
}

Entry[11] us_holidays = {
	@holiday("holiday:us:new-year", "New Year's Day", HOLIDAY_US),
	@holiday("holiday:us:mlk", "Martin Luther King Jr. Day", HOLIDAY_US),
	@holiday("holiday:us:presidents", "Presidents' Day", HOLIDAY_US),
	@holiday("holiday:us:memorial", "Memorial Day", HOLIDAY_US),
	@holiday("holiday:us:juneteenth", "Juneteenth", HOLIDAY_US),
	@holiday("holiday:us:independence", "Independence Day", HOLIDAY_US),
	@holiday("holiday:us:labor", "Labor Day", HOLIDAY_US),
	@holiday("holiday:us:columbus", "Columbus Day / Indigenous Peoples' Day", HOLIDAY_US),
	@holiday("holiday:us:veterans", "Veterans Day", HOLIDAY_US),
	@holiday("holiday:us:thanksgiving", "Thanksgiving", HOLIDAY_US),
	@holiday("holiday:us:christmas", "Christmas Day", HOLIDAY_US),
};

Entry[8] mx_holidays = {
	@holiday("holiday:mx:new-year", "Año Nuevo", HOLIDAY_MX),
	@holiday("holiday:mx:constitution", "Día de la Constitución", HOLIDAY_MX),
	@holiday("holiday:mx:juarez", "Natalicio de Benito Juárez", HOLIDAY_MX),
	@holiday("holiday:mx:labor", "Día del Trabajo", HOLIDAY_MX),
	@holiday("holiday:mx:independence", "Día de la Independencia", HOLIDAY_MX),
	@holiday("holiday:mx:transition", "Transmisión del Poder Ejecutivo", HOLIDAY_MX),
	@holiday("holiday:mx:revolution", "Día de la Revolución", HOLIDAY_MX),
	@holiday("holiday:mx:christmas", "Navidad", HOLIDAY_MX),
};

// Nth occurrence (1-based) of `weekday` (0 = Monday .. 6 = Sunday) in `month` of `year`
fn int nth_weekday(int year, int month, int weekday, int nth) @local
{
	int first = dates::day_of(year, month, 1);
	int offset = (weekday - dates::weekday(first) + 7) % 7;
	return first + offset + (nth - 1) * 7;
}

// Last occurrence of `weekday` (0 = Monday .. 6 = Sunday) in `month` of `year`
fn int last_weekday(int year, int month, int weekday) @local
{
	int last = dates::day_of(year, month, dates::days_in_month(year, month));
	int offset = (dates::weekday(last) - weekday + 7) % 7;
	return last - offset;
}

fn void push_holiday(Moments* out, Entry* e, int day, int from_day, int to_day, int year) @local
{
	if (day < from_day || day > to_day) return;
	long start = dates::moment_of(day, 0);
	out.push({ .entry = e, .start = start, .end = start + dates::DAY_MINUTES, .number = year });
}

fn void append_holidays(Moments* out, int from_day, int to_day, bool us, bool mx)
{
	if (!us && !mx) return;
	int first_year = dates::date_of(from_day).year;
	int last_year = dates::date_of(to_day).year;
	for (int y = first_year; y <= last_year; y++)
	{
		if (us)
		{
			push_holiday(out, &us_holidays[0], dates::day_of(y, 1, 1), from_day, to_day, y);
			push_holiday(out, &us_holidays[1], nth_weekday(y, 1, 0, 3), from_day, to_day, y);   // 3rd Mon Jan
			push_holiday(out, &us_holidays[2], nth_weekday(y, 2, 0, 3), from_day, to_day, y);   // 3rd Mon Feb
			push_holiday(out, &us_holidays[3], last_weekday(y, 5, 0), from_day, to_day, y);     // Last Mon May
			push_holiday(out, &us_holidays[4], dates::day_of(y, 6, 19), from_day, to_day, y);
			push_holiday(out, &us_holidays[5], dates::day_of(y, 7, 4), from_day, to_day, y);
			push_holiday(out, &us_holidays[6], nth_weekday(y, 9, 0, 1), from_day, to_day, y);   // 1st Mon Sep
			push_holiday(out, &us_holidays[7], nth_weekday(y, 10, 0, 2), from_day, to_day, y);  // 2nd Mon Oct
			push_holiday(out, &us_holidays[8], dates::day_of(y, 11, 11), from_day, to_day, y);
			push_holiday(out, &us_holidays[9], nth_weekday(y, 11, 3, 4), from_day, to_day, y);  // 4th Thu Nov
			push_holiday(out, &us_holidays[10], dates::day_of(y, 12, 25), from_day, to_day, y);
		}
		if (mx)
		{
			push_holiday(out, &mx_holidays[0], dates::day_of(y, 1, 1), from_day, to_day, y);
			push_holiday(out, &mx_holidays[1], nth_weekday(y, 2, 0, 1), from_day, to_day, y);   // 1st Mon Feb
			push_holiday(out, &mx_holidays[2], nth_weekday(y, 3, 0, 3), from_day, to_day, y);   // 3rd Mon Mar
			push_holiday(out, &mx_holidays[3], dates::day_of(y, 5, 1), from_day, to_day, y);
			push_holiday(out, &mx_holidays[4], dates::day_of(y, 9, 16), from_day, to_day, y);
			if (y >= 2024 && (y - 2024) % 6 == 0)
			{
				push_holiday(out, &mx_holidays[5], dates::day_of(y, 10, 1), from_day, to_day, y);
			}
			push_holiday(out, &mx_holidays[6], nth_weekday(y, 11, 0, 3), from_day, to_day, y);  // 3rd Mon Nov
			push_holiday(out, &mx_holidays[7], dates::day_of(y, 12, 25), from_day, to_day, y);
		}
	}
}
