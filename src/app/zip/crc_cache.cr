# Process-wide cache of file CRC32s, so resuming a zip download deep into the archive does
# not require re-reading every file before the resume offset.
#
# Entries are keyed on path, size and modification time: a modified file gets a new key.
#
# Least recently used entries are evicted first: the Hash keeps insertion order, a hit moves
# its entry to the end by reinserting it and `shift` drops the oldest one.
class CRCCache
  alias Key = {String, UInt64, Int64}
  MAX_ENTRIES = 100_000
  @@lock = Mutex.new
  @@store = Hash(Key, UInt32).new

  def self.key(file : FileSystem::FileSystemEntry) : Key
    {file.real_path, file.size, file.modification_time.to_unix_ns.to_i64}
  end

  def self.get?(file : FileSystem::FileSystemEntry) : UInt32?
    k = key(file)
    @@lock.synchronize do
      if crc32 = @@store.delete(k)
        @@store[k] = crc32
      end
      crc32
    end
  end

  def self.set(file : FileSystem::FileSystemEntry, crc32 : UInt32) : Nil
    k = key(file)
    @@lock.synchronize do
      @@store.shift if @@store.size >= MAX_ENTRIES
      @@store[k] = crc32
    end
  end
end
