require "http"
require "random/secure"

module HTTPRange
  extend self

  alias ByteRange = {UInt64, UInt64}

  # Past this many ranges (once coalesced) the `Range` header is ignored: each part costs a
  # multipart header and many tiny ranges are more likely abuse than a real client need.
  MAX_RANGES = 64

  # Parses a `Range` request header (RFC 9110 §14.1.2) for a representation of *size* bytes.
  #
  # Returns:
  # - `nil` when the header must be ignored and the full representation served: unit other
  #   than `bytes`, malformed spec, or too many ranges (RFC 9110 §14.2 allows ignoring it)
  # - `:unsatisfiable` when no range selects any byte of the representation (→ 416)
  # - the satisfiable inclusive `{first, last}` byte ranges otherwise, sorted with overlapping
  #   or adjacent ones coalesced (RFC 9110 §14.3): the archive is generated sequentially, so
  #   ranges can only be served in ascending order
  def parse(header : String, size : UInt64) : Array(ByteRange) | Symbol | Nil
    header = header.strip
    return nil unless header.size > 6 && header[0, 6].compare("bytes=", case_insensitive: true) == 0

    specs = header[6..].split(',').map(&.strip).reject(&.empty?)
    return nil if specs.empty?

    ranges = [] of ByteRange
    specs.each do |spec|
      case range = parse_spec(spec, size)
      when Nil
        return nil
      when ByteRange
        ranges << range
      end
      # :unsatisfiable specs are dropped, the others may still be served
    end
    return :unsatisfiable if ranges.empty?

    ranges = coalesce(ranges)
    return nil if ranges.size > MAX_RANGES
    ranges
  end

  private def parse_spec(spec : String, size : UInt64) : ByteRange | Symbol | Nil
    first_str, dash, last_str = spec.partition('-')
    return nil if dash.empty?
    first_str = first_str.strip
    last_str = last_str.strip

    if first_str.empty?
      # suffix-range: the last N bytes
      suffix = parse_digits(last_str) || return nil
      return :unsatisfiable if suffix == 0 || size == 0
      suffix = size if suffix > size
      return {size - suffix, size - 1}
    end

    first = parse_digits(first_str) || return nil
    last = if last_str.empty?
             UInt64::MAX
           else
             parse_digits(last_str) || return nil
           end
    return nil if last < first
    return :unsatisfiable if first >= size

    {first, Math.min(last, size - 1)}
  end

  private def coalesce(ranges : Array(ByteRange)) : Array(ByteRange)
    merged = [] of ByteRange
    ranges.sort.each do |first, last|
      if (prev = merged.last?) && first <= prev[1] + 1
        merged[-1] = {prev[0], Math.max(prev[1], last)}
      else
        merged << {first, last}
      end
    end
    merged
  end

  # Whether a `Range` may be honoured under the request's `If-Range` (RFC 9110 §13.1.5): true
  # when there is no `If-Range`, or when it names exactly the validator of this response.
  def if_range_ok?(request : HTTP::Request, etag : String, last_modified : String) : Bool
    if_range = request.headers["If-Range"]?.try(&.strip)
    return true if if_range.nil?

    if_range == etag || if_range == last_modified
  end

  # Framing of a `multipart/byteranges` body (RFC 9110 §14.6): each part is
  # `part_header` followed by the part's bytes, and the body ends with `multipart_end`.
  def new_boundary : String
    "zwip-#{Random::Secure.hex(16)}"
  end

  def multipart_content_type(boundary : String) : String
    "multipart/byteranges; boundary=#{boundary}"
  end

  def part_header(boundary : String, content_type : String, range : ByteRange, size : UInt64) : String
    "\r\n--#{boundary}\r\nContent-Type: #{content_type}\r\nContent-Range: bytes #{range[0]}-#{range[1]}/#{size}\r\n\r\n"
  end

  def multipart_end(boundary : String) : String
    "\r\n--#{boundary}--\r\n"
  end

  private def parse_digits(str : String) : UInt64?
    return nil if str.empty? || !str.each_char.all?(&.ascii_number?)
    str.to_u64?
  end
end
