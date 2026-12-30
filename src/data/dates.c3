// Days and moments, without time zones: 12:30 stays 12:30. A day is an int, the days since 1970-01-01. A moment is a
// long, the minutes since then.
module almanac::dates;

excuse { NOT_A_DATE }

const long DAY_MINUTES = 24 * 60;

struct Date
{
	int year;
	int month; // 1 to 12
	int day;   // 1 to 31
}

fn bool is_leap(int year) => year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

fn int days_in_month(int year, int month)
{
	int[12] days = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
	return month == 2 && is_leap(year) ? 29 : days[month - 1];
}

// Both count in years that begin in March, so that the leap day is the last one. Years from 1 on
fn int day_of(int year, int month, int day)
{
	int y = month > 2 ? year : year - 1;
	int m = month > 2 ? month - 3 : month + 9;
	return y * 365 + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + day - 1 - 719468;
}

fn Date date_of(int day)
{
	int days = day + 719468;
	int era = days / 146097; // 400 years
	int rest = days % 146097;
	int year = (rest - rest / 1460 + rest / 36524 - rest / 146096) / 365;
	int in_year = rest - (365 * year + year / 4 - year / 100);
	int m = (5 * in_year + 2) / 153;
	int month = m < 10 ? m + 3 : m - 9;
	return { year + era * 400 + (month <= 2 ? 1 : 0), month, in_year - (153 * m + 2) / 5 + 1 };
}

// 0 is Monday
fn int weekday(int day) => ((day + 3) % 7 + 7) % 7;

fn int week_start(int day) => day - weekday(day);

fn int month_start(int day)
{
	Date d = date_of(day);
	return day - d.day + 1;
}

// The same day in another month, or the last one if that month is shorter
fn int add_months(int day, int months)
{
	Date d = date_of(day);
	int all = d.year * 12 + d.month - 1 + months;
	int year = all / 12;
	int month = all % 12 + 1;
	int most = days_in_month(year, month);
	return day_of(year, month, d.day < most ? d.day : most);
}

fn int week_number(int day) // As ISO 8601 counts
{
	int thursday = week_start(day) + 3;
	return (thursday - day_of(date_of(thursday).year, 1, 1)) / 7 + 1;
}

fn int day_in(long moment) => (int)(moment >= 0 ? moment / DAY_MINUTES : (moment - DAY_MINUTES + 1) / DAY_MINUTES);

fn int minute_in(long moment) => (int)(moment - day_in(moment) * DAY_MINUTES);

fn long moment_of(int day, int minute) => day * DAY_MINUTES + minute;

fn int? digits(String text) @local
{
	int value;
	foreach (c : text)
	{
		if (c < '0' || c > '9') return NOT_A_DATE~;
		value = value * 10 + (c - '0');
	}
	return value;
}

fn int? parse_day(String text) // 2026-12-30
{
	if (text.len != 10 || text[4] != '-' || text[7] != '-') return NOT_A_DATE~;
	int year = digits(text[:4])!;
	int month = digits(text[5:2])!;
	int day = digits(text[8:2])!;
	if (year < 1 || month < 1 || month > 12 || day < 1 || day > days_in_month(year, month)) return NOT_A_DATE~;
	return day_of(year, month, day);
}

fn int? parse_minute(String text) // 12:30
{
	if (text.len != 5 || text[2] != ':') return NOT_A_DATE~;
	int hour = digits(text[:2])!;
	int minute = digits(text[3:2])!;
	if (hour > 23 || minute > 59) return NOT_A_DATE~;
	return hour * 60 + minute;
}

fn long? parse_moment(String text) // 2026-12-30T12:30, also with a space, or with seconds, which are ignored
{
	if (text.len != 16 && text.len != 19) return NOT_A_DATE~;
	if (text[10] != 'T' && text[10] != ' ') return NOT_A_DATE~;
	int day = parse_day(text[:10])!;
	int minute = parse_minute(text[11:5])!;
	return moment_of(day, minute);
}

fn void write_day(DString* out, int day)
{
	Date d = date_of(day);
	out.appendf("%04d-%02d-%02d", d.year, d.month, d.day);
}

fn void write_minute(DString* out, int minute) => (void)out.appendf("%02d:%02d", minute / 60, minute % 60);

fn void write_moment(DString* out, long moment)
{
	write_day(out, day_in(moment));
	out.append_char('T');
	write_minute(out, minute_in(moment));
}
