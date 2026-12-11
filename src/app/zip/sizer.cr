require "digest/sha1"
require "../filesystem.cr"
require "./entry_namer.cr"

# Computes the exact size of the archive `ZipWriteIO` will produce for the files added to
# it, along with validators identifying that archive's content.
class ZipSizer
  getter size : UInt64 = 0
  getter last_modified : Time = Time::UNIX_EPOCH

  @digest = Digest::SHA1.new
  @etag : String? = nil

  @namer = ZipEntryNamer.new

  def initialize
    @size += sizeof(ZipStructs::Zip64EndOfCentralDirectoryRecord)
    @size += sizeof(ZipStructs::Zip64EndOfCentralDirectoryLocator)
    @size += sizeof(ZipStructs::EndOfCentralDirectoryRecord)
  end

  def add(file : FileSystem::FileSystemEntry) : Nil
    # Must match ZipWriteIO#add, the archive size depends on it
    file_path = @namer.name_for(file)
    return if file_path.nil?

    @digest.update "#{file.path}\0#{file_path}\0#{file.size}\0#{file.modification_time.to_unix_ns}\n"
    @last_modified = file.modification_time if file.modification_time > @last_modified

    @size += sizeof(ZipStructs::LocalFileHeader)
    @size += file_path.encode("UTF-8").size
    @size += sizeof(ZipStructs::Zip64ExtraField)
    @size += file.size
    @size += sizeof(ZipStructs::DataDescriptor64)
    @size += sizeof(ZipStructs::CentralDirectoryHeader)
    @size += file_path.encode("UTF-8").size
    @size += sizeof(ZipStructs::Zip64ExtraFieldCDR)
  end

  # Strong entity tag of the archive: same files, sizes and mtimes produce the same bytes.
  def etag : String
    @etag ||= %("#{@digest.final.hexstring}")
  end
end
