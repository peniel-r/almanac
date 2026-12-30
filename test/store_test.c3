module almanac::store_test @test;
import almanac::data, almanac::dates, std::io, std::core::test;

fn void saves_and_reads() => @pool()
{
	Folder folder = new_folder("saves");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	add_todo(&a, "Taxes");
	add_todo(&a, "Milk");
	Entry changed = a.entries[1].get_ref(0).copy();
	data::set_text(&changed.title, "Changed");
	a.put(changed)!!;
	a.close();

	Store b;
	b.open(folder.path, "desk", TODAY)!!;
	defer b.close();
	test::eq(b.entries[1].len(), 2);
	assert(has(&b, "Changed"));
	String text = folder.read("todos.jsonl");
	b.reload()!!;
	assert(!b.is_outdated());
	test::eq(folder.read("todos.jsonl"), text); // Reading does not write
	assert(folder.read(".gitattributes").contains("merge=union"));
	assert(!file::exists(folder.file("todos.jsonl.new")));
}

fn void two_programs_change_the_same_file() => @pool()
{
	Folder folder = new_folder("two");
	Store a;
	Store b;
	a.open(folder.path, "desk", TODAY)!!;
	b.open(folder.path, "laptop", TODAY)!!;
	defer { a.close(); b.close(); }
	add_todo(&a, "From a");
	add_todo(&b, "From b"); // Has not seen that of a
	assert(a.is_outdated());
	a.reload()!!;
	assert(has(&a, "From a") && has(&a, "From b"));
	test::eq(a.conflicts.len(), 0);
}

fn void a_union_loses_nothing() => @pool()
{
	// Both PCs begin with the same two lines, and each changes another one. Git keeps all four
	Folder folder = new_folder("union");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	add_todo(&a, "One");
	add_todo(&a, "Two");
	String before = folder.read("todos.jsonl");
	rename(&a, "One", "One, desk");
	String desk = folder.read("todos.jsonl");
	a.close();

	folder.write("todos.jsonl", before);
	Store b;
	b.open(folder.path, "laptop", TODAY)!!;
	rename(&b, "Two", "Two, laptop");
	String laptop = folder.read("todos.jsonl");

	folder.write("todos.jsonl", string::tformat("<<<<<<< HEAD\n%s=======\n%s>>>>>>> other\n", desk, laptop));
	b.reload()!!;
	defer b.close();
	test::eq(b.entries[1].len(), 2);
	assert(has(&b, "One, desk") && has(&b, "Two, laptop"));
	test::eq(b.conflicts.len(), 0);
	test::eq(b.problems[1].len(), 0);
}

fn void asks_if_both_changed_it() => @pool()
{
	Folder folder = new_folder("both");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	add_todo(&a, "One");
	String before = folder.read("todos.jsonl");
	rename(&a, "One", "One, desk");
	String desk = folder.read("todos.jsonl");
	a.close();
	folder.write("todos.jsonl", before);
	Store b;
	b.open(folder.path, "laptop", TODAY)!!;
	defer b.close();
	rename(&b, "One", "One, laptop");
	folder.write("todos.jsonl", desk.tconcat(folder.read("todos.jsonl")));
	b.reload()!!;
	test::eq(b.entries[1].len(), 1); // Shown once
	test::eq(b.conflicts.len(), 1);
	test::eq(b.conflicts[0].versions.len(), 2);

	add_todo(&b, "Another one"); // Saving something else keeps both
	b.reload()!!;
	test::eq(b.conflicts.len(), 1);
	test::eq(b.conflicts[0].versions.len(), 2);

	sz second = b.conflicts[0].versions.get_ref(1).title == "One, desk" ? 1 : 0;
	b.settle(0, second)!!;
	b.reload()!!;
	test::eq(b.conflicts.len(), 0);
	assert(has(&b, "One, desk") && !has(&b, "One, laptop"));
	folder.write("todos.jsonl", desk.tconcat(folder.read("todos.jsonl"))); // The other PC still has its version
	b.reload()!!;
	test::eq(b.conflicts.len(), 0);
}

fn void a_change_by_hand_is_not_lost() => @pool()
{
	Folder folder = new_folder("hand");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	defer a.close();
	add_todo(&a, "One");
	String phone = folder.read("todos.jsonl").treplace("One", "One, phone");
	rename(&a, "One", "One, desk");
	folder.write("todos.jsonl", phone.tconcat(folder.read("todos.jsonl")));
	a.reload()!!;
	test::eq(a.conflicts.len(), 1);
}

fn void takes_lines_without_an_id() => @pool()
{
	Folder folder = new_folder("noid");
	folder.write("todos.jsonl", "{\"title\":\"Buy milk\"}\r\n{\"title\":\"Buy milk\"}");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	defer a.close();
	test::eq(a.entries[1].len(), 1);
	assert(folder.read("todos.jsonl").contains(`"id":`)); // Written at once
	Entry milk = a.entries[1].get_ref(0).copy();
	milk.done = TODAY;
	a.put(milk)!!;
	folder.write("todos.jsonl", folder.read("todos.jsonl").tconcat("{\"title\":\"Buy milk\"}\n")); // Again
	a.reload()!!;
	test::eq(a.entries[1].len(), 2);
	a.reload()!!;
	test::eq(a.entries[1].len(), 2);
}

fn void deleted_stays_deleted() => @pool()
{
	Folder folder = new_folder("deleted");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	add_todo(&a, "One");
	add_todo(&a, "Two");
	String before = folder.read("todos.jsonl");
	a.remove(TODO, a.entries[1].get_ref(0).id)!!;
	test::eq(a.entries[1].len(), 1);
	folder.write("todos.jsonl", folder.read("todos.jsonl").tconcat(before));
	a.reload()!!;
	test::eq(a.entries[1].len(), 1);
	a.close();

	Store later;
	later.open(folder.path, "desk", TODAY + data::KEEP_DELETED)!!;
	defer later.close();
	add_todo(&later, "Three");
	assert(!folder.read("todos.jsonl").contains("deleted"));
}

fn void keeps_what_it_cannot_read() => @pool()
{
	Folder folder = new_folder("broken");
	folder.write("todos.jsonl", "{\"title\":\"Good\"}\n{\"title\":\"cut o\n\xff\xfe\n\n");
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	defer a.close();
	test::eq(a.problems[1].len(), 2);
	add_todo(&a, "New");
	String text = folder.read("todos.jsonl");
	assert(text.contains("{\"title\":\"cut o\n\xff\xfe\n"));
	assert(has(&a, "Good"));
}

fn void reads_a_long_life() => @pool() // The budget: 10,000 entries in 200 ms, in the optimized program. This one is slower
{
	Folder folder = new_folder("many");
	DString text;
	text.tinit(2_000_000);
	for (int i = 0; i < 10_000; i++)
	{
		text.appendf(`{"id":"e%05d","title":"Entry %d","start":"20%02d-%02d-%02dT10:00","end":"2026-12-31T10:00","v":{"desk":1}}`,
			i, i, i % 26, i % 12 + 1, i % 28 + 1);
		text.append_char('\n');
	}
	folder.write("events.jsonl", text.str_view());
	Store a;
	a.open(folder.path, "desk", TODAY)!!;
	defer a.close();
	test::eq(a.entries[0].len(), 10_000);
	test::eq(a.problems[0].len(), 0);
}

module almanac::store_test;
import almanac::data, almanac::dates, std::io, std::os::win32;

const int TODAY = 20817; // 2026-12-30

struct Folder
{
	String path; // Temporary, as all of this
}

fn Folder new_folder(String name) // Empty
{
	Folder folder = { string::tformat(`build\test-data\%s-%d`, name, (int)win32::getCurrentProcessId()) };
	(void)win32::createDirectoryW(`build\test-data`.to_temp_wstring()!!, null);
	(void)win32::createDirectoryW(folder.path.to_temp_wstring()!!, null);
	foreach (file : (String[]) { "events.jsonl", "todos.jsonl", "calendars.jsonl", ".gitattributes" })
	{
		(void)win32::deleteFileW(folder.file(file).to_temp_wstring()!!);
	}
	return folder;
}

fn String Folder.file(self, String name) => string::tformat(`%s\%s`, self.path, name);
fn String Folder.read(self, String name) => (String)file::load_temp(self.file(name))!!;
fn void Folder.write(self, String name, String text) => file::save(self.file(name), text)!!;

fn void add_todo(Store* store, String title) => store.put(data::new_entry(TODO, title))!!;

fn bool has(Store* store, String title)
{
	foreach (&e : store.entries[1]) if (e.title == title) return true;
	return false;
}

fn void rename(Store* store, String from, String to)
{
	foreach (&e : store.entries[1])
	{
		if (e.title != from) continue;
		Entry copy = e.copy();
		data::set_text(&copy.title, to);
		store.put(copy)!!;
		return;
	}
	unreachable("no entry %s", from);
}
