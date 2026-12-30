module almanac::git_test @test;
import almanac::data, almanac::dates, almanac::store_test, std::core::test, std::io;

// What docs/files.md promises, with the git of this PC
fn void merges_without_a_conflict() => @pool()
{
	Folder folder = store_test::new_folder("git");
	Store a;
	a.open(folder.path, "desk", store_test::TODAY)!!;
	foreach (title : (String[]) { "One", "Two", "Three" }) store_test::add_todo(&a, title);
	a.close();
	git(folder, `init -q -b main`);
	git(folder, `config user.name Test`);
	git(folder, `config user.email test@example.com`);
	git(folder, `add -A`);
	git(folder, `commit -qm first`);

	git(folder, `checkout -qb laptop`);
	a.open(folder.path, "laptop", store_test::TODAY)!!;
	store_test::rename(&a, "One", "One, laptop");
	store_test::rename(&a, "Two", "Two, laptop");
	store_test::add_todo(&a, "Four");
	a.close();
	git(folder, `commit -qam laptop`);

	git(folder, `checkout -q main`);
	a.open(folder.path, "desk", store_test::TODAY)!!;
	store_test::rename(&a, "Two", "Two, desk");
	store_test::rename(&a, "Three", "Three, desk");
	store_test::add_todo(&a, "Five");
	git(folder, `commit -qam desk`);
	git(folder, `merge -q -m merged laptop`); // Fails the test if git stops

	a.reload()!!;
	defer a.close();
	test::eq(a.problems[1].len(), 0);
	test::eq(a.entries[1].len(), 5);
	foreach (title : (String[]) { "One, laptop", "Three, desk", "Four", "Five" }) assert(store_test::has(&a, title), "%s", title);
	test::eq(a.conflicts.len(), 1); // Two
	test::eq(a.conflicts[0].versions.len(), 2);
}

fn void merges_occurrence_changes() => @pool()
{
	Folder folder = store_test::new_folder("git_occ");
	folder.write("events.jsonl", "{\"id\":\"series1\",\"title\":\"Weekly\",\"start\":\"2026-12-02T09:00\",\"end\":\"2026-12-02T10:00\",\"repeat\":\"weekly\",\"until\":\"2026-12-30\"}\n");
	Store a;
	a.open(folder.path, "desk", store_test::TODAY)!!;
	a.close();
	git(folder, `init -q -b main`);
	git(folder, `config user.name Test`);
	git(folder, `config user.email test@example.com`);
	git(folder, `add -A`);
	git(folder, `commit -qm first`);

	int dec9 = dates::parse_day("2026-12-09")!!;
	int dec16 = dates::parse_day("2026-12-16")!!;
	int dec23 = dates::parse_day("2026-12-23")!!;

	// Laptop changes Dec 9 and Dec 23
	git(folder, `checkout -qb laptop`);
	a.open(folder.path, "laptop", store_test::TODAY)!!;
	Entry l9 = a.find(EVENT, "series1").copy();
	data::set_text(&l9.title, "Dec 9 laptop");
	l9.start = dates::parse_moment("2026-12-09T11:00")!!;
	l9.end = dates::parse_moment("2026-12-09T12:00")!!;
	a.put_occurrence(l9, "series1", dec9)!!;
	Entry l23 = a.find(EVENT, "series1").copy();
	data::set_text(&l23.title, "Dec 23 laptop");
	l23.start = dates::parse_moment("2026-12-23T11:00")!!;
	l23.end = dates::parse_moment("2026-12-23T12:00")!!;
	a.put_occurrence(l23, "series1", dec23)!!;
	a.close();
	git(folder, `commit -qam laptop`);

	// Desk skips Dec 16 and also changes Dec 23
	git(folder, `checkout -q main`);
	a.open(folder.path, "desk", store_test::TODAY)!!;
	a.skip_occurrence("series1", dec16)!!;
	Entry d23 = a.find(EVENT, "series1").copy();
	data::set_text(&d23.title, "Dec 23 desk");
	d23.start = dates::parse_moment("2026-12-23T15:00")!!;
	d23.end = dates::parse_moment("2026-12-23T16:00")!!;
	a.put_occurrence(d23, "series1", dec23)!!;
	git(folder, `commit -qam desk`);
	git(folder, `merge -q -m merged laptop`);

	a.reload()!!;
	defer a.close();
	test::eq(a.problems[0].len(), 0);
	test::eq(a.conflicts.len(), 1); // Only Dec 23 conflicted; Dec 9 and Dec 16 merged cleanly
	Moments m;
	m.init(mem);
	defer m.free();
	data::occurrences(&m, &a, dates::parse_day("2026-12-01")!!, dates::parse_day("2026-12-31")!!);
	test::eq(m.len(), 4); // Dec 2, Dec 9 (changed), Dec 23 (conflict), Dec 30; Dec 16 skipped
	test::eq(m[1].entry.title, "Dec 9 laptop");
}

module almanac::git_test;
import almanac::store_test;
import libc;

fn void git(Folder folder, String arguments)
{
	String command = string::tformat(`git -C "%s" -c core.autocrlf=false %s`, folder.path, arguments);
	int code = libc::system(command.zstr_tcopy());
	assert(code == 0, "git %s: %d", arguments, code);
}
