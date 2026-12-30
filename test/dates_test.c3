module almanac::dates_test @test;
import almanac::dates, std::core::test;

fn void counts_from_1970()
{
	test::eq(dates::day_of(1970, 1, 1), 0);
	test::eq(dates::weekday(0), 3); // A Thursday
	test::eq(dates::weekday(dates::day_of(2026, 12, 30)), 2);
	test::eq(dates::week_number(dates::day_of(2027, 1, 3)), 53);
	test::eq(dates::week_number(dates::day_of(2027, 1, 4)), 1);
}

fn void survives_the_round_trip()
{
	int expected = dates::day_of(1900, 1, 1);
	for (int year = 1900; year <= 2100; year++)
	{
		for (int month = 1; month <= 12; month++)
		{
			for (int day = 1; day <= dates::days_in_month(year, month); day++)
			{
				int found = dates::day_of(year, month, day);
				Date d = dates::date_of(found);
				assert(found == expected && d.year == year && d.month == month && d.day == day,
				       "%d-%d-%d", year, month, day);
				expected++;
			}
		}
	}
}

fn void adds_months()
{
	test::eq(dates::add_months(dates::day_of(2026, 1, 31), 1), dates::day_of(2026, 2, 28));
	test::eq(dates::add_months(dates::day_of(2026, 12, 5), 1), dates::day_of(2027, 1, 5));
	test::eq(dates::add_months(dates::day_of(2026, 1, 5), -1), dates::day_of(2025, 12, 5));
}

fn void reads_and_writes() => @pool()
{
	DString out;
	out.tinit();
	long moment = dates::parse_moment("2026-12-30T12:30")!!;
	dates::write_moment(&out, moment);
	test::eq(out.str_view(), "2026-12-30T12:30");
	test::eq(dates::day_in(-1), -1);
	test::eq(dates::minute_in(-1), 1439);
}

fn void refuses_what_is_no_date()
{
	String[*] wrong = { "", "2026-13-01", "2026-02-30", "2026-1-1", "2026-00-10", "0000-01-01", "2026/01/01", "2026-01-0x" };
	foreach (text : wrong) assert(@catch(dates::parse_day(text)), "took %s", text);
	assert(@catch(dates::parse_moment("2026-12-30T24:00")));
	assert(@catch(dates::parse_moment("2026-12-30T12:60")));
	assert(@catch(dates::parse_moment("2026-12-30")));
}
