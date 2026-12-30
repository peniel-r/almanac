module almanac::ics_test @test;
import almanac::data, almanac::dates, almanac::store_test, std::core::test;

const String SAMPLE_ICS =
	"BEGIN:VCALENDAR\r\n"
	"VERSION:2.0\r\n"
	"PRODID:-//Outlook//EN\r\n"
	"BEGIN:VTIMEZONE\r\n"
	"TZID:Central Standard Time\r\n"
	"END:VTIMEZONE\r\n"
	"BEGIN:VEVENT\r\n"
	"UID:outlook-meeting-1@example.com\r\n"
	"DTSTART;TZID=\"Central Standard Time\":20261230T100000\r\n"
	"DTEND;TZID=\"Central Standard Time\":20261230T110000\r\n"
	"SUMMARY:Team\\, Weekly\r\n"
	"LOCATION:Room 4\r\n"
	"DESCRIPTION:Line one\\nLine two\r\n"
	" and folded\r\n"
	"RRULE:FREQ=WEEKLY;COUNT=4\r\n"
	"EXDATE;TZID=\"Central Standard Time\":20270106T100000\r\n"
	"BEGIN:VALARM\r\n"
	"TRIGGER:-PT15M\r\n"
	"ACTION:DISPLAY\r\n"
	"END:VALARM\r\n"
	"END:VEVENT\r\n"
	"BEGIN:VEVENT\r\n"
	"UID:outlook-meeting-1@example.com\r\n"
	"RECURRENCE-ID;TZID=\"Central Standard Time\":20270113T100000\r\n"
	"DTSTART;TZID=\"Central Standard Time\":20270114T140000\r\n"
	"DTEND;TZID=\"Central Standard Time\":20270114T150000\r\n"
	"SUMMARY:Team, moved\r\n"
	"END:VEVENT\r\n"
	"BEGIN:VEVENT\r\n"
	"UID:all-day-1@example.com\r\n"
	"DTSTART;VALUE=DATE:20261228\r\n"
	"DTEND;VALUE=DATE:20261230\r\n"
	"SUMMARY:Holiday\r\n"
	"END:VEVENT\r\n"
	"BEGIN:VEVENT\r\n"
	"UID:complex-repeat@example.com\r\n"
	"DTSTART:20261230T080000Z\r\n"
	"DURATION:PT45M\r\n"
	"SUMMARY:Biweekly\r\n"
	"RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE\r\n"
	"END:VEVENT\r\n"
	"BEGIN:VTODO\r\n"
	"UID:todo-1@example.com\r\n"
	"SUMMARY:File taxes\r\n"
	"DUE;VALUE=DATE:20270115\r\n"
	"END:VTODO\r\n"
	"END:VCALENDAR\r\n";

fn void imports_idempotently_and_reports_limits() => @pool()
{
	Folder folder = store_test::new_folder("ics");
	Store store;
	store.open(folder.path, "desk", store_test::TODAY)!!;
	defer store.close();

	ImportReport first = data::import_ics(&store, SAMPLE_ICS, "work")!!;
	test::eq(first.added, 5); // 3 base events + 1 recurrence override + 1 todo
	test::eq(first.updated, 0);
	test::eq(first.unchanged, 0);
	test::eq(first.unsupported_repeat, 1); // INTERVAL=2;BYDAY=...
	test::eq(first.stripped_timezone, 1);

	// Importing the exact same file again must not duplicate anything
	ImportReport second = data::import_ics(&store, SAMPLE_ICS, "work")!!;
	test::eq(second.added, 0);
	test::eq(second.updated, 0);
	test::eq(second.unchanged, 5);

	// Check occurrences of the weekly meeting: Dec 30, (Jan 6 skipped by EXDATE), Jan 14 (moved from Jan 13), Jan 20
	Moments m;
	m.init(mem);
	defer m.free();
	data::occurrences(&m, &store, dates::parse_day("2026-12-30")!!, dates::parse_day("2027-01-31")!!);
	int team_count = 0;
	bool found_moved = false;
	foreach (&one : m)
	{
		if (one.entry.title == "Team, Weekly")
		{
			team_count++;
			test::eq(one.entry.place, "Room 4");
			test::eq(one.entry.notes, "Line one\nLine twoand folded");
			test::eq(one.entry.remind, 15);
			test::eq(one.entry.calendar, "work");
		}
		if (one.entry.title == "Team, moved")
		{
			found_moved = true;
			test::eq(one.start, dates::parse_moment("2027-01-14T14:00")!!);
		}
	}
	test::eq(team_count, 2); // Dec 30 and Jan 20
	assert(found_moved);

	// Check todo
	test::eq(store.entries[Kind.TODO.ordinal].len(), 1);
	test::eq(store.entries[Kind.TODO.ordinal][0].title, "File taxes");
	test::eq(store.entries[Kind.TODO.ordinal][0].due, dates::parse_day("2027-01-15")!!);
}
