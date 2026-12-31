module almanac::ui_test @test;
import almanac::ui, almanac::form, almanac::settings, almanac::edit, almanac::data, almanac::dates, std::core::test;

fn void understands_days_and_times()
{
	int today = dates::parse_day("2026-12-30")!!; // A Wednesday
	test::eq(form::read_day("2027-01-15", today)!!, today + 16);
	test::eq(form::read_day(" 12-31 ", today)!!, today + 1);
	test::eq(form::read_day("Tomorrow", today)!!, today + 1);
	test::eq(form::read_day("wed", today)!!, today);
	test::eq(form::read_day("Tue", today)!!, today + 6);
	foreach (bad : (String[]) { "", "2026-02-30", "x", "13-40", "we", "12-3é" }) assert(!@ok(form::read_day(bad, today)), "%s", bad);

	test::eq(form::read_time("9")!!, 540);
	test::eq(form::read_time("930")!!, 570);
	test::eq(form::read_time("09:30")!!, 570);
	test::eq(form::read_time("0:00")!!, 0);
	foreach (bad : (String[]) { "", ":", "24:00", "9:75", "-1", "9:3:", "12345", "9:" }) assert(!@ok(form::read_time(bad)), "%s", bad);
}

fn void a_form_gives_back_what_it_got() => @pool()
{
	int today = dates::parse_day("2026-12-30")!!;
	foreach (line : (String[]) {
		`{"id":"a","title":"Lunch","start":"2026-12-30T12:30","end":"2026-12-30T13:30","place":"Bar","notes":"a\nb"}`,
		`{"id":"a","title":"Trip","start":"2026-12-28","end":"2026-12-31","repeat":"yearly","until":"2030-01-01"}`,
		`{"id":"a","title":"Night","start":"2026-12-30T22:00","end":"2026-12-31T00:00"}` })
	{
		Entry e = data::read_entry(EVENT, line)!!;
		Entry same = e.copy();
		Edit[form::FIELDS] fields;
		form::fill(&fields, &e);
		test::eq(form::read(&fields, &e, today).text, "");
		assert(e.has_same_content(&same), "%s", line);
		foreach (&field : fields) field.free();
		e.free();
		same.free();
	}
}

fn void says_what_is_wrong() => @pool()
{
	int today = dates::parse_day("2026-12-30")!!;
	Entry e = data::new_entry(EVENT, "Lunch");
	e.start = dates::moment_of(today, 600);
	e.end = e.start + 60;
	Edit[form::FIELDS] fields;
	form::fill(&fields, &e);
	fields[Field.END_TIME.ordinal].init("9:00");
	test::eq(form::read(&fields, &e, today).field, Field.END_TIME);
	form::step(&fields, START_TIME, 1, today); // Both move
	test::eq(fields[Field.START_TIME.ordinal].str(), "10:15");
	test::eq(fields[Field.END_TIME.ordinal].str(), "09:15");
	form::step(&fields, START_DAY, -1, today);
	test::eq(fields[Field.END_DAY.ordinal].str(), "2026-12-29");
	fields[Field.TITLE.ordinal].init("  ");
	test::eq(form::read(&fields, &e, today).field, Field.TITLE);
	foreach (&field : fields) field.free();
	e.free();
}

fn void settings_survive_damage() => @pool()
{
	Settings s;
	s.read(`{"folder":"D:\\Life","window":[-8,0,1200,800],"maximized":true,"holidays_us":true,"holidays_mx":true,"hidden":["work","home"],"later":{"x":[1]},"view":"month","theme":"nord","accent":"teal","backdrop":"mica","opacity":"35","text_color":"light","animation":"off","transparency":"on"}`);
	test::eq(s.folder, `D:\Life`);
	test::eq(s.holidays_us, true);
	test::eq(s.holidays_mx, true);
	test::eq(s.theme, "nord");
	test::eq(s.accent, "teal");
	test::eq(s.backdrop, "mica");
	test::eq(s.opacity, "35");
	test::eq(s.text_color, "light");
	test::eq(s.animation, "off");
	test::eq(s.transparency, "on");
	test::eq(s.window[0], -8);
	assert(s.is_hidden("home"));
	s.toggle("home");
	assert(!s.is_hidden("home"));
	String text = s.write();
	Settings again;
	again.read(text);
	test::eq(again.write(), text);
	foreach (bad : (String[]) { "", "{", "[]", `{"folder":3,"window":[1,2],"hidden":7`, "\xff" }) again.read(bad);
	test::eq(again.folder, `D:\Life`);
	s.free();
	again.free();
}

fn void the_uppermost_part_gets_the_click()
{
	Parts parts;
	defer parts.all.free();
	parts.add({ .id = 1, .role = BUTTON, .visible = { 0, 0, 100, 100 }, .takes_focus = true }, "below");
	parts.top = 1;
	parts.add({ .id = 2, .role = BUTTON, .visible = { 50, 50, 100, 100 } }, "surface");
	parts.add({ .id = 3, .role = BUTTON, .visible = { 60, 60, 10, 10 }, .takes_focus = true }, "a");
	parts.add({ .id = 4, .role = TEXT, .visible = { 60, 60, 10, 10 } }, "label");
	parts.add({ .id = 5, .role = BUTTON, .visible = { 80, 60, 10, 10 }, .takes_focus = true }, "b");
	test::eq((int)parts.at(65, 65).id, 3);
	test::eq((int)parts.at(55, 55).id, 2);
	test::eq((int)parts.at(10, 10).id, 1);
	assert(!parts.at(300, 10));
	test::eq((int)parts.next(0, true).id, 3); // Never the one below
	test::eq((int)parts.next(3, true).id, 5);
	test::eq((int)parts.next(5, true).id, 3);
	test::eq((int)parts.next(3, false).id, 5);
	test::eq((int)parts.next(0, false).id, 5);
	parts.clear();
	assert(!parts.next(3, true));
}

fn void taken_by_a_later_day() // An event past midnight has a part on each of its days
{
	long start = dates::moment_of(100, 20 * 60);
	// Its first part is taken: the upper edge is the start
	test::eq(form::start_of_dragged(start, 0, dates::moment_of(101, 9 * 60)), dates::moment_of(101, 9 * 60));
	// The part of the next day begins at midnight, 4 hours after the start. Where it was, nothing changes
	test::eq(form::start_of_dragged(start, 1, dates::moment_of(101, 0)), start);
	test::eq(form::start_of_dragged(start, 1, dates::moment_of(101, 60)), start + 60);
	test::eq(form::start_of_dragged(start, 1, dates::moment_of(100, 23 * 60)), start - 60);
	test::eq(form::start_of_dragged(start, 1, dates::moment_of(103, 0)), start + 2 * dates::DAY_MINUTES);
}

fn void neighbor_gets_the_focus() // After something was deleted
{
	Parts parts;
	parts.all.init(mem);
	defer parts.all.free();
	parts.add({ .id = 1, .action = TODO, .key = "a" }, "");
	parts.add({ .id = 9, .action = FINISH, .key = "b" }, "");
	parts.add({ .id = 2, .action = TODO, .key = "b" }, "");
	parts.add({ .id = 3, .action = TODO, .key = "c" }, "");
	test::eq((int)parts.neighbor(1), 2);
	test::eq((int)parts.neighbor(3), 2);
	test::eq((int)parts.neighbor(7), 0);
}
