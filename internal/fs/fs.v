module fs

import os

// LocaleFile is one Fluent resource found by walk_locale_dir. rel is the path
// relative to the walked directory: "<tag>.ftl" or "<tag>/<file>.ftl".
pub struct LocaleFile {
pub:
	path string
	rel  string
}

// walk_locale_dir lists the Fluent resources under path in sorted path order.
// Only a top-level "<tag>.ftl" and one level of "<tag>/<file>.ftl" are
// resources; dot entries, symbolic links and other files are skipped. Tags are
// not validated: rel is the input of the resource path grammar.
pub fn walk_locale_dir(path string) ![]LocaleFile {
	if !os.is_dir(path) {
		return error('locale directory "${path}" is not a directory')
	}
	mut files := []LocaleFile{}
	for entry in walk_entries(path)! {
		if entry.starts_with('.') {
			continue
		}
		full := os.join_path(path, entry)
		if os.is_link(full) {
			continue
		}
		if os.is_dir(full) {
			for name in walk_entries(full)! {
				if name.starts_with('.') || !name.ends_with('.ftl') {
					continue
				}
				file := os.join_path(full, name)
				if os.is_link(file) {
					continue
				}
				files << LocaleFile{
					path: file
					rel:  '${entry}/${name}'
				}
			}
		} else if entry.ends_with('.ftl') {
			files << LocaleFile{
				path: full
				rel:  entry
			}
		}
	}
	files.sort(a.path < b.path)
	return files
}

// walk_files lists the files under path whose name ends with ext, in sorted path
// order. Dot entries, symbolic links and the directories in skip are left out.
pub fn walk_files(path string, ext string, skip []string) ![]string {
	mut files := []string{}
	for entry in walk_entries(path)! {
		if entry.starts_with('.') {
			continue
		}
		full := os.join_path(path, entry)
		if os.is_link(full) {
			continue
		}
		if os.is_dir(full) {
			if entry in skip {
				continue
			}
			files << walk_files(full, ext, skip)!
			continue
		}
		if entry.ends_with(ext) {
			files << full
		}
	}
	return files
}

// walk_entries lists a directory in sorted order, so the walk does not depend on
// the file system's order.
pub fn walk_entries(path string) ![]string {
	mut entries := os.ls(path) or { return error('cannot list "${path}": ${err.msg()}') }
	entries.sort()
	return entries
}

// resource_tag extracts the raw locale tag from a walked resource path: the
// directory name for "<tag>/<file>.ftl" and the file stem for "<tag>.ftl".
pub fn resource_tag(rel string) string {
	segments := rel.split('/')
	if segments.len == 2 {
		return segments[0]
	}
	return segments[0][..segments[0].len - 4]
}

// write_atomic writes content to path through a sibling temporary file, so a
// failed write leaves the existing destination intact. The parent directory is
// created when it is missing.
pub fn write_atomic(path string, content string) ! {
	dir := os.dir(path)
	if dir != '' && dir != '.' && !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	tmp := '${path}.${os.getpid()}.tmp'
	os.write_file(tmp, content) or {
		os.rm(tmp) or {}
		return err
	}
	os.mv(tmp, path, overwrite: true) or {
		os.rm(tmp) or {}
		return err
	}
}
