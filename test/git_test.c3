module almanac::git_test @test;
import almanac::data, almanac::store_test, std::core::test, std::io;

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

module almanac::git_test;
import almanac::store_test;
import libc;

fn void git(Folder folder, String arguments)
{
	String command = string::tformat(`git -C "%s" -c core.autocrlf=false %s`, folder.path, arguments);
	int code = libc::system(command.zstr_tcopy());
	assert(code == 0, "git %s: %d", arguments, code);
}
