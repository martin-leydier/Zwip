require "../http_range.cr"

# Write-only IO that forwards to *io* only the bytes whose logical position falls within one of
# the inclusive *ranges* (sorted, disjoint), while keeping track of the logical position of
# every byte written (or skipped) through it.
#
# When *part_headers* is given, `part_headers[i]` is sent right before the first byte of
# `ranges[i]`, and *trailer* after the last byte of the last range: this frames a
# `multipart/byteranges` body.
#
# Once every range has been written, any further write or skip raises `Done`, so the producer
# can stop generating data nobody will receive.
class YieldingRangeWriter < IO
  class Done < Exception
  end

  CHUNK_SIZE = 64 * 1024

  getter ranges : Array(HTTPRange::ByteRange)
  @pos : UInt64 = 0
  # Index of the range being (or next to be) written
  @current : Int32 = 0
  # Whether the part header of the current range has been sent
  @started : Bool = false
  @since_last_yield : Int32 = 0

  def initialize(@io : IO, @ranges : Array(HTTPRange::ByteRange), @part_headers : Array(String)? = nil, @trailer : String? = nil)
    super()
    if (headers = @part_headers) && headers.size != @ranges.size
      raise ArgumentError.new("Expected one part header per range")
    end
  end

  # Number of bytes sent to the underlying IO once every range has been written.
  def self.output_size(ranges : Array(HTTPRange::ByteRange), part_headers : Array(String)? = nil, trailer : String? = nil) : UInt64
    size = ranges.sum(0u64) { |first, last| last - first + 1 }
    size += part_headers.sum(0u64) { |h| h.bytesize.to_u64 } if part_headers
    size += trailer.bytesize.to_u64 if trailer
    size
  end

  def read(slice : Bytes)
    raise IO::Error.new "Unsupported operation"
  end

  def write(slice : Bytes) : Nil
    return if slice.empty?
    raise Done.new if done?

    start = @pos
    stop = @pos + slice.size # exclusive
    @pos = stop
    sent = 0

    while !done?
      first, last = @ranges[@current]
      break if stop <= first

      from = (Math.max(start, first) - start).to_i32
      to = (Math.min(stop - 1, last) - start).to_i32 # inclusive
      begin_part unless @started
      send(slice[from, to - from + 1])
      sent += to - from + 1

      break if last >= stop
      end_part
    end

    yield_if_needed(slice.size - sent)
  end

  private def begin_part : Nil
    @started = true
    if headers = @part_headers
      @io.write headers[@current].to_slice
    end
  end

  private def end_part : Nil
    @current += 1
    @started = false
    if done? && (trailer = @trailer)
      @io.write trailer.to_slice
    end
  end

  private def send(selected : Bytes) : Nil
    offset = 0
    while offset < selected.size
      len = Math.min(CHUNK_SIZE, selected.size - offset)
      @io.write(selected[offset, len])
      offset += len
      yield_if_needed len
    end
  end

  # Calls Fiber.yield if enough bytes have been read/sent since last yield
  private def yield_if_needed(n : Int32) : Nil
    @since_last_yield += n
    return if @since_last_yield < CHUNK_SIZE
    @since_last_yield = 0
    Fiber.yield
  end

  # Advances the logical position by *n* bytes without data, those bytes must lie outside of
  # every range (see `#wants?`).
  def skip(n : UInt64)
    return if n == 0
    raise Done.new if done?
    raise ArgumentError.new("Cannot skip bytes inside a selected range") if wants?(@pos, n)
    @pos += n
  end

  # Whether any of the *len* bytes starting at logical position *from* is in a range.
  def wants?(from : UInt64, len : UInt64) : Bool
    return false if len == 0
    to = from + len - 1
    (@current...@ranges.size).any? do |i|
      first, last = @ranges[i]
      break false if first > to
      from <= last
    end
  end

  def done? : Bool
    @current >= @ranges.size
  end

  def pos : UInt64
    @pos
  end

  def tell : UInt64
    @pos
  end

  def flush
    @io.flush
  end
end
