module almanac::agenda_test @test;
import almanac::data, almanac::dates, almanac::store_test, std::core::test;

fn void across_midnight_and_over_days() => @pool()
{
	Store store = with(`{"title":"Night","start":"2026-12-30T22:00","end":"2026-12-31T02:00"}`, `{"title":"Trip","start":"2026-12-28","end":"2026-12-31"}`);
	defer store.close();
	test::eq(count(&store, "2026-12-30", "2026-12-30"), 2);
	test::eq(count(&store, "2026-12-31", "2026-12-31"), 2);
	test::eq(count(&store, "2027-01-01", "2027-01-02"), 0);
	test::eq(count(&store, "2026-12-27", "2026-12-27"), 0);
	test::eq(count(&store, "2026-12-28", "2026-12-28"), 1);
}

fn void repeats() => @pool()
{
	Store store = with(`{"title":"m","start":"2026-01-31T10:00","repeat":"monthly"}`, "");
	test::eq(count(&store, "2026-01-01", "2026-12-31"), 7); // Only months with a 31st
	test::eq(count(&store, "2036-02-01", "2036-02-29"), 0);
	test::eq(count(&store, "2036-03-01", "2036-03-31"), 1);
	store.close();

	store = with(`{"title":"y","start":"2024-02-29","repeat":"yearly"}`, "");
	test::eq(count(&store, "2024-01-01", "2033-12-31"), 3);
	store.close();

	store = with(`{"title":"w","start":"2026-12-02T09:00","repeat":"weekly","until":"2026-12-16"}`, "");
	test::eq(count(&store, "2026-12-01", "2027-02-01"), 3); // The last day counts
	test::eq(count(&store, "2026-12-16", "2026-12-16"), 1);
	test::eq(count(&store, "2026-12-23", "2026-12-23"), 0);
	store.close();

	store = with(`{"title":"d","start":"2020-01-01T23:00","end":"2020-01-02T01:00","repeat":"daily"}`, "");
	test::eq(count(&store, "2026-12-30", "2026-12-30"), 2); // That of the day before ends on this one
	store.close();
}

fn void arranges_what_overlaps()
{
	Moment[4] m = {
		{ .start = 600, .end = 720 }, { .start = 630, .end = 660 }, { .start = 645, .end = 700 }, { .start = 720, .end = 780 },
	};
	data::arrange(&m);
	for (int i = 0; i < 3; i++)
	{
		test::eq(m[i].column, i);
		test::eq(m[i].columns, 3);
	}
	test::eq(m[3].column, 0);
	test::eq(m[3].columns, 1);

	Moment[40] many;
	foreach (&one : many) *one = { .start = 1, .end = 2 };
	data::arrange(&many); // More than there are columns
	test::eq(many[39].columns, 16);
}

fn void finds_the_next_reminder() => @pool()
{
	Store store = with(`{"title":"a","start":"2026-12-30T10:00","remind":10}`, `{"title":"b","start":"2026-12-01T09:00","repeat":"daily","remind":0}`);
	defer store.close();
	Reminder first = data::next_reminder(&store, dates::parse_moment("2026-12-30T09:00")!!)!!;
	test::eq(first.entry.title, "a");
	test::eq(first.at, dates::parse_moment("2026-12-30T09:50")!!);
	Reminder second = data::next_reminder(&store, first.at)!!;
	test::eq(second.entry.title, "b");
	test::eq(second.at, dates::parse_moment("2026-12-31T09:00")!!);
}

fn void changes_and_skips_one_occurrence() => @pool()
{
	Store store = with(`{"id":"rep1","title":"Standup","start":"2026-12-02T09:00","end":"2026-12-02T09:30","repeat":"weekly","until":"2026-12-23"}`, "");
	defer store.close();
	test::eq(count(&store, "2026-12-01", "2026-12-31"), 4);

	// Skip Dec 9
	int dec9 = dates::parse_day("2026-12-09")!!;
	store.skip_occurrence("rep1", dec9)!!;
	test::eq(count(&store, "2026-12-01", "2026-12-31"), 3);
	test::eq(count(&store, "2026-12-09", "2026-12-09"), 0);

	// Move and rename Dec 16 to Dec 17 14:00
	int dec16 = dates::parse_day("2026-12-16")!!;
	Entry changed = store.find(EVENT, "rep1").copy();
	data::set_text(&changed.title, "Standup (moved)");
	changed.start = dates::parse_moment("2026-12-17T14:00")!!;
	changed.end = dates::parse_moment("2026-12-17T14:30")!!;
	store.put_occurrence(changed, "rep1", dec16)!!;
	test::eq(count(&store, "2026-12-16", "2026-12-16"), 0);
	test::eq(count(&store, "2026-12-17", "2026-12-17"), 1);
	test::eq(count(&store, "2026-12-01", "2026-12-31"), 3);

	// Deleting the moved occurrence keeps Dec 16 skipped
	String ex_id = data::exception_id("rep1", dec16);
	defer ex_id.free(mem);
	store.remove(EVENT, ex_id)!!;
	test::eq(count(&store, "2026-12-16", "2026-12-17"), 0);
	test::eq(count(&store, "2026-12-01", "2026-12-31"), 2);

	// Deleting the whole series removes everything
	store.remove(EVENT, "rep1")!!;
	test::eq(count(&store, "2026-12-01", "2026-12-31"), 0);
}

fn void computes_us_and_mexican_holidays()
{
	Moments us;
	us.init(mem);
	defer us.free();
	data::append_holidays(&us, dates::parse_day("2026-01-01")!!, dates::parse_day("2026-12-31")!!, true, false);
	test::eq(us.len(), 11);
	test::eq(dates::day_in(us[1].start), dates::parse_day("2026-01-19")!!); // MLK Day
	test::eq(dates::day_in(us[3].start), dates::parse_day("2026-05-25")!!); // Memorial Day
	test::eq(dates::day_in(us[6].start), dates::parse_day("2026-09-07")!!); // Labor Day
	test::eq(dates::day_in(us[9].start), dates::parse_day("2026-11-26")!!); // Thanksgiving

	Moments mx;
	mx.init(mem);
	defer mx.free();
	data::append_holidays(&mx, dates::parse_day("2026-01-01")!!, dates::parse_day("2026-12-31")!!, false, true);
	test::eq(mx.len(), 7);
	test::eq(dates::day_in(mx[1].start), dates::parse_day("2026-02-02")!!); // Constitución (1st Mon Feb)
	test::eq(dates::day_in(mx[2].start), dates::parse_day("2026-03-16")!!); // Benito Juárez (3rd Mon Mar)
	test::eq(dates::day_in(mx[5].start), dates::parse_day("2026-11-16")!!); // Revolución (3rd Mon Nov)

	Moments mx2030;
	mx2030.init(mem);
	defer mx2030.free();
	data::append_holidays(&mx2030, dates::parse_day("2030-01-01")!!, dates::parse_day("2030-12-31")!!, false, true);
	test::eq(mx2030.len(), 8); // Includes Oct 1 presidential transition
	test::eq(dates::day_in(mx2030[5].start), dates::parse_day("2030-10-01")!!);
}

module almanac::agenda_test;
import almanac::data, almanac::dates, almanac::store_test;

fn Store with(String first, String second)
{
	Folder folder = store_test::new_folder("agenda");
	folder.write("events.jsonl", string::tformat("%s\n%s\n", first, second));
	Store store;
	store.open(folder.path, "desk", store_test::TODAY)!!;
	return store;
}

fn sz count(Store* store, String from, String to)
{
	Moments moments;
	moments.init(mem);
	defer moments.free();
	data::occurrences(&moments, store, dates::parse_day(from)!!, dates::parse_day(to)!!);
	return moments.len();
}
