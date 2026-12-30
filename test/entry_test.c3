module almanac::entry_test @test;
import almanac::data, almanac::dates, std::core::test, std::math::random;

fn String again(Kind kind, String line) @local // What is written after reading a line; temporary
{
	Entry e = data::read_entry(kind, line)!!;
	defer e.free();
	DString out;
	out.tinit();
	data::write_entry(&out, &e);
	return out.str_view().tcopy();
}

fn void survives_the_round_trip() => @pool()
{
	String[*] lines = {
		`{"title":"Lunch","start":"2026-12-30T12:30","end":"2026-12-30T13:30","calendar":"home","v":{"desk":2}}`,
		`{"id":"a","title":"Say \"hi\" \\ é 🎂 \ud83c\udf82","start":"2026-12-30","notes":"one\ntwo\ttabs"}`,
		`{"id":"b","title":"x","start":"2026-01-31","end":"2026-02-02","repeat":"monthly","until":"2027-01-01","remind":10,"future":{"a":[1,2,{"b":null}]},"more":-1.5e3}`,
	};
	foreach (line : lines)
	{
		String once = again(EVENT, line);
		test::eq(again(EVENT, once), once); // Byte for byte
	}
	String kept = again(EVENT, lines[2]);
	assert(kept.contains(`"future":{"a":[1,2,{"b":null}]},"more":-1.5e3,`), "%s", kept);
	assert(kept.contains(`"end":"2026-02-02"`), "%s", kept);
	assert(again(EVENT, lines[1]).contains("🎂 🎂"));
}

fn void notices_a_change_by_hand() => @pool()
{
	String line = again(TODO, `{"id":"a","title":"Taxes","due":"2027-01-15"}`);
	Entry same = data::read_entry(TODO, line)!!;
	defer same.free();
	assert(!same.is_by_hand);
	test::eq(same.changes_of(data::BY_HAND), 1);

	Entry changed = data::read_entry(TODO, line.treplace("Taxes", "Taxes!"))!!;
	defer changed.free();
	assert(changed.is_by_hand);
	test::eq(changed.changes_of(data::BY_HAND), 2);
	test::eq(data::compare(&same, &changed), Order.OLDER);

	Entry spaced = data::read_entry(TODO, line.treplace(`"title":`, ` "title" : `))!!; // Only written differently
	defer spaced.free();
	assert(!spaced.is_by_hand);
}

fn void gives_the_same_id_twice() => @pool()
{
	Entry a = data::read_entry(TODO, `{"title":"Buy milk"}`)!!;
	Entry b = data::read_entry(TODO, `{ "title": "Buy milk" }`)!!;
	Entry c = data::read_entry(TODO, `{"title":"Buy bread"}`)!!;
	defer { a.free(); b.free(); c.free(); }
	test::eq(a.id, b.id);
	assert(a.id != c.id);
	assert(a.has_new_id);
	test::eq(a.id.len, 10);
}

fn Entry with_counts(String counts) @local => data::read_entry(TODO, string::tformat(`{"id":"a","title":"t","v":%s,"sum":"%s"}`,
	counts, "f41466fc"))!!;

fn void knows_the_newer_version() => @pool()
{
	Entry a = data::new_entry(TODO, "t");
	Entry b = data::new_entry(TODO, "t");
	defer { a.free(); b.free(); }
	a.count("desk", 2);
	b.count("desk", 3);
	test::eq(data::compare(&a, &b), Order.OLDER);
	test::eq(data::compare(&b, &a), Order.NEWER);
	a.touch("laptop");
	test::eq(data::compare(&a, &b), Order.BOTH);
	b.count("laptop", 1);
	test::eq(data::compare(&a, &b), Order.OLDER);
	a.count("desk", 3);
	test::eq(data::compare(&a, &b), Order.SAME);
	data::set_text(&b.title, "other");
	test::eq(data::compare(&a, &b), Order.BOTH); // The same count for two texts: do not trust it
}

fn void refuses_what_it_would_show_wrongly() => @pool()
{
	String[*] wrong = {
		``, `{`, `{}`, `[]`, `null`, `{"title":5,"start":"2026-12-30"}`, `{"title":"x"}`, `{"title":"x","start":"soon"}`,
		`{"title":"x","start":"2026-12-30"} more`, `{"title":"x","start":"2026-12-30T10:00","end":"2026-12-30T09:00"}`,
		`{"title":"x","start":"2026-12-30","repeat":"sometimes"}`, `{"title":"x","start":"2026-12-30","v":{"a":0}}`,
		`{"title":"x","start":"2026-12-30","v":{"a":99999999999}}`, `{"title":"\ud83c","start":"2026-12-30"}`,
		`{"title":"x","start":"2026-12-30","remind":-5}`, "{\"title\":\"\xff\",\"start\":\"2026-12-30\"}",
		`{"deleted":"2026-12-30"}`, `{"title":"x","start":"2026-12-30","x":01x}`,
	};
	foreach (line : wrong)
	{
		Entry? e = data::read_entry(EVENT, line);
		if (try e)
		{
			e.free();
			assert(false, "took %s", line);
		}
	}
}

fn void survives_damage() => @pool()
{
	String line = again(EVENT, `{"id":"a","title":"Say \"hi\" é 🎂","start":"2026-12-30T10:00","notes":"a\nb","x":[1,{"y":"\u00e9"}],"v":{"desk":2,"pc":1}}`);
	Lcg64Random random;
	random.set_seed("almanac!");
	int taken;
	for (int i = 0; i < 20_000; i++) @pool()
	{
		char[] damaged = ((char[])line.tcopy());
		for (int k = 0; k < 1 + i % 4; k++) damaged[(sz)random.next(damaged.len)] = (char)random.next(256);
		String text = (String)damaged[:1 + (sz)random.next(damaged.len)];
		if (i % 2) text = (String)damaged;
		Entry? e = data::read_entry(EVENT, text);
		if (try e)
		{
			String once;
			DString out;
			out.tinit();
			data::write_entry(&out, &e);
			Entry second = data::read_entry(EVENT, out.str_view()[..^2])!!; // What we write, we can read
			second.free();
			e.free();
			taken++;
		}
	};
	assert(taken > 100 && taken < 19_000, "%d", taken); // Otherwise this tests nothing
}
