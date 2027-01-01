# Random reads through a mapping

`RawMappedFile::OpenRandomRange` (`include/gufo/ext/platform/mapped_file.hpp`)
maps a range of an open file for random reads on hosts where a read call costs
more than a page touch. It returns false on Linux, where callers keep
`ReadFileAt`. Additive; extensions need no change.
