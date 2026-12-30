// The folder with the entries. The files are the truth: each change reads them again if someone else has written them, such
// as git, adds the change, and replaces the file as a whole. docs/files.md says how versions are compared.
module almanac::data;
import almanac::dates, std::io, std::sort, std::collections::list, std::os::win32, std::time::clock;

excuse { NO_FOLDER, CANNOT_WRITE }

const int KEEP_DELETED = 180; // Days. Without this trace, a merge with an old file would bring an entry back
const String ATTRIBUTES = "*.jsonl merge=union text eol=lf\n";

alias Entries = List{Entry};

struct Conflict // An entry that was changed on two PCs, and none of the versions knows of the other
{
	Kind kind;
	Entries versions; // At least two
}

struct Stamp @local
{
	ulong written;
	ulong size;
	bool exists;
}

struct Store
{
	String folder;
	String pc;
	int today;
	Entries[3] entries;       // By kind, sorted by time. Without the deleted ones. In a conflict, the first version
	Entries[3] deleted;
	List{String}[3] problems; // Lines that nobody understands. They stay in the file
	List{Conflict} conflicts;
	Stamp[3] stamps;
	bool[3] has_markers;      // Of an unfinished merge
}

fn void? Store.open(&self, String folder, String pc, int today)
{
	*self = {};
	self.folder = folder.copy(mem);
	self.pc = pc.copy(mem);
	self.today = today;
	foreach (&entries : self.entries) entries.init(mem);
	foreach (&entries : self.deleted) entries.init(mem);
	foreach (&lines : self.problems) lines.init(mem);
	self.conflicts.init(mem);
	defer catch self.close();
	@pool()
	{
		if (!file::is_dir(folder) && !win32::createDirectoryW(folder.to_temp_wstring()!, null)) return NO_FOLDER~;
		self.write_attributes()!;
	};
	self.reload()!;
}

fn void Store.close(&self)
{
	for (int k = 0; k < 3; k++)
	{
		self.clear((Kind)k);
		self.entries[k].free();
		self.deleted[k].free();
		self.problems[k].free();
	}
	self.conflicts.free();
	self.folder.free(mem);
	self.pc.free(mem);
	*self = {};
}

fn void free_all(Entries* entries) @local
{
	foreach (&e : *entries) e.free();
	entries.clear();
}

fn void Store.clear(&self, Kind kind)
{
	int k = kind.ordinal;
	free_all(&self.entries[k]);
	free_all(&self.deleted[k]);
	foreach (&line : self.problems[k]) line.free(mem);
	self.problems[k].clear();
	for (sz i = self.conflicts.len(); i > 0; i--)
	{
		Conflict* conflict = &self.conflicts[i - 1];
		if (conflict.kind != kind) continue;
		free_all(&conflict.versions);
		conflict.versions.free();
		self.conflicts.remove_at(i - 1);
	}
}

fn String Store.path(&self, String name) => string::tformat(`%s\%s`, self.folder, name); // Temporary

fn void? Store.write_attributes(&self) // So that git never stops in our files with a conflict
{
	String path = self.path(".gitattributes");
	String text = (String)file::load_temp(path) ?? "";
	if (text.contains("*.jsonl")) return;
	if (text.len > 0 && !text.ends_with("\n")) text = text.tconcat("\n");
	file::save(path, text.tconcat(ATTRIBUTES)) ?? CANNOT_WRITE~!;
}

fn bool Stamp.is_same(self, Stamp other)
{
	return self.written == other.written && self.size == other.size && self.exists == other.exists;
}

fn Stamp stamp_of(String path) @local => @pool()
{
	Win32_FILE_ATTRIBUTE_DATA data;
	WString? wide = path.to_temp_wstring();
	if (catch wide) return {};
	if (!win32::getFileAttributesExW(wide, STANDARD, &data)) return {};
	return { .written = ((ulong)data.ftLastWriteTime.dwHighDateTime << 32) | data.ftLastWriteTime.dwLowDateTime,
	         .size = ((ulong)data.nFileSizeHigh << 32) | data.nFileSizeLow, .exists = true };
}

fn bool Store.is_outdated(&self) => @pool() // Whether someone else has written a file
{
	for (int k = 0; k < 3; k++)
	{
		Stamp now = stamp_of(self.path(((Kind)k).file));
		if (!now.is_same(self.stamps[k])) return true;
	}
	return false;
}

fn void? Store.reload(&self)
{
	for (int k = 0; k < 3; k++)
	{
		Kind kind = (Kind)k;
		self.read(kind)!;
		// What was written by hand gets its id and its version in the file at once. If two PCs do it, they write the same
		bool is_by_hand;
		foreach (&e : self.entries[k]) is_by_hand |= e.is_by_hand;
		if (is_by_hand && !self.has_markers[k]) self.write(kind)!;
	}
}

fn bool is_marker(String line) @local
{
	foreach (marker : (String[]) { "<<<<<<<", "=======", ">>>>>>>", "|||||||" }) if (line.starts_with(marker)) return true;
	return false;
}

fn void? Store.read(&self, Kind kind)
{
	int k = kind.ordinal;
	char[] text;
	Stamp stamp;
	@pool()
	{
		String path = self.path(kind.file);
		stamp = stamp_of(path);
		if (stamp.exists) text = file::load(mem, path)!; // Before anything is thrown away
	};
	defer if (text.len > 0) mem::free(text.ptr);

	self.clear(kind);
	self.stamps[k] = stamp;
	self.has_markers[k] = false;
	Entries all;
	all.init(mem);
	defer all.free();
	String rest = (String)text;
	if (rest.starts_with("\xEF\xBB\xBF")) rest = rest[3..]; // Some editors begin files with this
	while (rest.len > 0)
	{
		sz end = rest.index_of_char('\n') ?? rest.len;
		String line = rest[:end].trim();
		rest = end + 1 < rest.len ? rest[end + 1..] : "";
		if (line.len == 0) continue;
		if (is_marker(line))
		{
			self.has_markers[k] = true;
			continue;
		}
		Entry? e = read_entry(kind, line);
		if (try e)
		{
			all.push(e);
		}
		else
		{
			self.problems[k].push(line.copy(mem));
		}
	}
	self.sort_out(kind, &all);
}

fn int by_id(Entry a, Entry b) @local
{
	int order = a.id.compare_to(b.id);
	return order != 0 ? order : (int)a.has_new_id - (int)b.has_new_id;
}

// Finds the versions of the same entry, and keeps those that no other one knows of. Takes over the entries
fn void Store.sort_out(&self, Kind kind, Entries* all)
{
	int k = kind.ordinal;
	sort::quicksort(all.array_view(), &by_id);
	self.separate_new_ones(all);
	Entries kept;
	kept.init(mem);
	defer kept.free();
	sz at;
	while (at < all.len())
	{
		sz end = at + 1;
		while (end < all.len() && all.get_ref(end).id == all.get_ref(at).id) end++;
		kept.clear();
		for (sz i = at; i < end; i++) keep_newest(&kept, all.get(i));
		at = end;
		self.add(kind, &kept);
	}
	sort::quicksort(self.entries[k].array_view(), &by_time);
}

// A line without an id got one from its text. If that belongs to an entry that is different by now, someone wants the
// same thing again, such as milk
fn void Store.separate_new_ones(&self, Entries* all)
{
	bool is_changed;
	for (sz i = 1; i < all.len(); i++)
	{
		Entry* e = all.get_ref(i);
		if (!e.has_new_id || all.get_ref(i - 1).id != e.id || all.get_ref(i - 1).has_same_content(e)) continue;
		for (ulong salt = 1; ; salt++)
		{
			String id = make_id(hash_of(e, salt * 1000));
			bool is_free = true;
			foreach (&other : *all) if (other.id == id) is_free = other.has_same_content(e);
			if (!is_free)
			{
				id.free(mem);
				continue;
			}
			set_text(&e.id, id);
			id.free(mem);
			break;
		}
		is_changed = true;
	}
	if (is_changed) sort::quicksort(all.array_view(), &by_id);
}

fn void keep_newest(Entries* kept, Entry e) @local
{
	for (sz i = kept.len(); i > 0; i--)
	{
		Entry* other = kept.get_ref(i - 1);
		Order order = compare(other, &e);
		if (order == BOTH && other.has_same_content(&e)) // Both PCs did the same
		{
			foreach (count : e.v) if (count.changes > other.changes_of(count.pc)) other.count(count.pc, count.changes);
			order = NEWER;
		}
		if (order == SAME || order == NEWER)
		{
			e.free();
			return;
		}
		if (order == OLDER)
		{
			other.free();
			kept.remove_at(i - 1);
		}
	}
	kept.push(e);
}

fn void Store.add(&self, Kind kind, Entries* versions) // Takes them over
{
	int k = kind.ordinal;
	if (versions.len() > 1)
	{
		Conflict conflict = { .kind = kind };
		conflict.versions.init(mem);
		foreach (&e : *versions) conflict.versions.push(*e);
		self.conflicts.push(conflict);
		foreach (&e : *versions)
		{
			if (e.deleted != NO_DAY) continue;
			self.entries[k].push(e.copy());
			return;
		}
		return;
	}
	Entry e = versions.get(0);
	if (e.deleted == NO_DAY)
	{
		self.entries[k].push(e);
	}
	else
	{
		self.deleted[k].push(e);
	}
}

fn long time_of(Entry* e) @local => e.kind == EVENT ? e.start : e.due == NO_DAY ? long::max : dates::moment_of(e.due, 0);

fn int by_time(Entry a, Entry b)
{
	long x = time_of(&a);
	long y = time_of(&b);
	if (x != y) return x < y ? -1 : 1;
	return a.id.compare_to(b.id);
}

fn void? Store.write(&self, Kind kind)
{
	int k = kind.ordinal;
	DString text;
	text.init(mem);
	defer text.free();
	foreach (&e : self.entries[k])
	{
		Conflict* conflict = self.conflict_of(kind, e.id);
		if (!conflict)
		{
			write_entry(&text, e);
			continue;
		}
		foreach (&version : conflict.versions) write_entry(&text, version);
	}
	foreach (&e : self.deleted[k])
	{
		if (self.today - e.deleted < KEEP_DELETED || (e.on != NO_DAY && self.today - e.on < KEEP_DELETED)) write_entry(&text, e);
	}
	foreach (line : self.problems[k])
	{
		text.append_string(line);
		text.append_char('\n');
	}
	@pool()
	{
		String path = self.path(kind.file);
		replace_file(path, text.str_view())!;
		self.stamps[k] = stamp_of(path);
	};
	foreach (&e : self.entries[k])
	{
		e.is_by_hand = false;
		e.has_new_id = false;
	}
}

extern fn Win32_BOOL flush_file(Win32_HANDLE file) @cname("FlushFileBuffers") @local;
extern fn Win32_BOOL write_file(Win32_HANDLE file, void* data, uint size, uint* written, void* overlapped) @cname("WriteFile") @local;
extern fn Win32_BOOL move_file(WString from, WString to, uint flags) @cname("MoveFileExW") @local;
const uint CREATE_ALWAYS @local = 2;
const uint REPLACE_EXISTING @local = 1;
const uint WRITE_THROUGH @local = 8;

// The new file is complete and on the disk before it takes the place of the old one
fn void? replace_file(String path, String text) => @pool()
{
	WString target = path.to_temp_wstring()!;
	WString fresh = path.tconcat(".new").to_temp_wstring()!;
	Win32_HANDLE file = win32::createFileW(fresh, win32::GENERIC_WRITE, 0, null, CREATE_ALWAYS, 0, null);
	if (file == win32::INVALID_HANDLE_VALUE) return CANNOT_WRITE~;
	uint written;
	bool is_written = write_file(file, text.ptr, (uint)text.len, &written, null) != 0 && written == text.len;
	is_written = flush_file(file) != 0 && is_written;
	win32::closeHandle(file);
	// Another program, such as a virus scanner, may have the old one open for a moment
	for (int i = 0; is_written && i < 20; i++)
	{
		if (move_file(fresh, target, REPLACE_EXISTING | WRITE_THROUGH)) return;
		win32::sleep(10);
	}
	win32::deleteFileW(fresh);
	return CANNOT_WRITE~;
}

fn Conflict* Store.conflict_of(&self, Kind kind, String id)
{
	foreach (&conflict : self.conflicts) if (conflict.kind == kind && conflict.versions.get_ref(0).id == id) return conflict;
	return null;
}

fn Entry* Store.find(&self, Kind kind, String id) // Valid until the next change
{
	foreach (&e : self.entries[kind.ordinal]) if (e.id == id) return e;
	return null;
}

fn Entry* Store.find_any(&self, Kind kind, String id) // Including deleted entries, so version counts are kept
{
	Entry* found = self.find(kind, id);
	if (found) return found;
	foreach (&e : self.deleted[kind.ordinal]) if (e.id == id) return e;
	return null;
}

fn void? Store.change(&self, Entry e) // Takes it over, also when it fails
{
	Kind kind = e.kind;
	int k = kind.ordinal;
	bool is_current;
	@pool()
	{
		is_current = stamp_of(self.path(kind.file)).is_same(self.stamps[k]);
	};
	if (!is_current)
	{
		if (catch err = self.read(kind))
		{
			e.free();
			return err~;
		}
	}
	// All versions once more, together with the new one
	Entries all;
	all.init(mem);
	defer all.free();
	all.push(e);
	foreach (&other : self.entries[k]) if (!self.conflict_of(kind, other.id)) all.push(other.copy());
	foreach (&other : self.deleted[k]) all.push(other.copy());
	foreach (&conflict : self.conflicts)
	{
		if (conflict.kind == kind) foreach (&version : conflict.versions) all.push(version.copy());
	}
	List{String} problems = self.problems[k];
	self.problems[k] = {};
	self.problems[k].init(mem);
	self.clear(kind);
	self.problems[k].free();
	self.problems[k] = problems;
	self.sort_out(kind, &all);
	self.write(kind)!;
}

// Saves an entry, new or changed. Takes it over
fn void? Store.put(&self, Entry e)
{
	if (e.id.len == 0) e.id = make_id(random_number());
	e.touch(self.pc);
	return self.change(e);
}

fn void? Store.remove(&self, Kind kind, String id)
{
	Entry* e = self.find(kind, id);
	if (!e) return;
	Entry trace = new_entry(kind, "");
	set_text(&trace.id, id);
	if (e.of.len > 0)
	{
		set_text(&trace.of, e.of);
		trace.on = e.on;
	}
	foreach (count : e.v) trace.count(count.pc, count.changes);
	trace.deleted = self.today;
	return self.put(trace);
}

// Skips one occurrence of a repeating event by writing a deleted exception entry
fn void? Store.skip_occurrence(&self, String parent_id, int on_day)
{
	String id = exception_id(parent_id, on_day);
	defer id.free(mem);
	Entry trace = new_entry(EVENT, "");
	set_text(&trace.id, id);
	set_text(&trace.of, parent_id);
	trace.on = on_day;
	Entry* old = self.find_any(EVENT, id);
	if (old) foreach (count : old.v) trace.count(count.pc, count.changes);
	trace.deleted = self.today;
	return self.put(trace);
}

// Saves one changed occurrence of a repeating event as its own entry. Takes over `e`
fn void? Store.put_occurrence(&self, Entry e, String parent_id, int on_day)
{
	String id = exception_id(parent_id, on_day);
	set_text(&e.id, id);
	id.free(mem);
	set_text(&e.of, parent_id);
	e.on = on_day;
	set_text(&e.repeat, "");
	e.until = NO_DAY;
	e.deleted = NO_DAY;
	foreach (&count : e.v) if (count.pc.len > 0) count.pc.free(mem);
	if (e.v.len > 0) mem::free(e.v.ptr);
	e.v = {};
	Entry* old = self.find_any(EVENT, e.id);
	if (old) foreach (count : old.v) e.count(count.pc, count.changes);
	return self.put(e);
}

// The user has chosen one version of a conflict. It then knows of all others
fn void? Store.settle(&self, sz conflict, sz version)
{
	Entries* versions = &self.conflicts[conflict].versions;
	Entry chosen = versions.get_ref(version).copy();
	foreach (&other : *versions)
	{
		foreach (count : other.v) if (count.changes > chosen.changes_of(count.pc)) chosen.count(count.pc, count.changes);
	}
	return self.put(chosen);
}

extern fn int gen_random(void* algorithm, void* buffer, uint size, uint flags) @cname("BCryptGenRandom") @local;

fn ulong random_number() @local
{
	ulong number;
	if (gen_random(null, &number, ulong::size, 2) != 0) number = (ulong)clock::now() * 11400714819323198485;
	return number;
}
