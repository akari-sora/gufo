# Random reads through a mapping

`RawMappedFile::OpenRandomRange` (`include/gufo/ext/platform/mapped_file.hpp`)
maps a range of an open file for random reads on hosts where a read call costs
more than a page touch. It returns false on Linux, where callers keep
`ReadFileAt`. `RawMappedFile::CopyOut` copies from any view and reports a page
the disk cannot deliver instead of ending the process. Additive; extensions
need no change.
