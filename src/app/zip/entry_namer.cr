require "../filesystem.cr"

# Assigns each file added to an archive its entry name.
#
# The same file (same real path) added twice is skipped, while two different files whose entry
# names clash are both kept: the later one gets a numbered name, `a.txt` then `a (2).txt`.
# Names differing only in case clash too, since extracting them on a case-insensitive
# filesystem (Windows, macOS) would overwrite one with the other.
#
# Naming is deterministic: the same files added in the same order always get the same names.
# `ZipSizer` and `ZipWriteIO` each use their own namer and rely on that to agree on the archive
# layout, as does resuming a download, which rebuilds the archive from scratch.
class ZipEntryNamer
  @seen_paths = Set(String).new
  @taken_names = Set(String).new

  # The entry name for *file*, or `nil` when that same file was already added.
  def name_for(file : FileSystem::FileSystemEntry) : String?
    return nil unless @seen_paths.add?(file.real_path)

    name = file.zip_entry_name
    return name if take?(name)

    slash = name.rindex('/')
    dir = slash ? name[..slash] : ""
    base = slash ? name[(slash + 1)..] : name
    ext = File.extname(base)
    stem = base.chomp(ext)
    n = 2
    loop do
      candidate = "#{dir}#{stem} (#{n})#{ext}"
      return candidate if take?(candidate)
      n += 1
    end
  end

  private def take?(name : String) : Bool
    @taken_names.add?(name.downcase)
  end
end
