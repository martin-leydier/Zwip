require "slang"
require "kemal"
require "html"

require "./app/config.cr"
require "./app/file_storage.cr"
require "./app/filesystem.cr"
require "./app/helper.cr"
require "./app/http_range.cr"
require "./app/io_helpers/yielding_range_writer.cr"
require "./app/zip/writer.cr"
require "./macros/helper.cr"

version = gen_version

before_get do |env|
  request_path = full_path env
  if dot_segments?(URI.decode_www_form(env.request.path, plus_to_space: false)) || !valid_path?(request_path)[0]
    # redirect closes the response: Kemal then skips the remaining filters and the route
    env.redirect "/", 307
    halt env
  end

  # Empty segments (`//a/`, `/%2Fa/`) are redirected to the canonical path: links built from
  # a path starting with `//` would be protocol-relative, pointing to another host
  decoded = decoded_path(env)
  if decoded.includes?("//")
    location = url_path(decoded, trailing_slash: decoded.ends_with?('/'))
    location += "?#{env.request.query}" if env.request.query
    env.redirect location, 301
    halt env
  end
end

get "/#{RESERVED_PATHS[:health]}" do |env|
  halt env
end

get "/#{RESERVED_PATHS[:download]}" do |env|
  # only the paths are needed: no need to index directories' content
  cart = get_cart(env, 0)
  view "site/download"
end

def send_single_file(file, env)
  file.open_verified do |f|
    env.response.headers["ETag"] = file_etag(file)
    env.response.headers["Last-Modified"] = HTTP.format_time(file.modification_time)
    log({action: "Download started", files: [file.path], estimated_size: file.size, range: env.request.headers["Range"]?}, env)
    # Serving the verified descriptor: opening *real_path* again could open another file
    path = FileSystem::PROC_FD ? "/proc/self/fd/#{f.fd}" : file.real_path
    send_file env, path, file.mime, filename: file.basename, disposition: "attachment"
  end
  env
rescue e : FileSystem::ChangedError
  # Raised before anything is sent: answered like any other invalid path
  log({action: "Download refused", files: [file.path], reason: e.message}, env)
  env.redirect "/#{RESERVED_PATHS[:download]}"
  env
end

def send_zip(indexed, sizer, env)
  zip_size = sizer.size
  etag = sizer.etag
  last_modified = HTTP.format_time(sizer.last_modified)
  env.response.content_type = "application/zip"
  env.response.headers["Content-Disposition"] = "attachment; filename=\"download.zip\""
  env.response.headers["Accept-Ranges"] = "bytes"
  env.response.headers["ETag"] = etag
  env.response.headers["Last-Modified"] = last_modified
  ranges = [{0u64, zip_size - 1}]
  part_headers = trailer = nil
  range_header = env.request.headers["Range"]?

  # Range handling is only defined for GET (RFC 9110 §14.2): a HEAD gets the full 200 headers
  if env.request.method == "GET" && range_header && HTTPRange.if_range_ok?(env.request, etag, last_modified)
    case parsed = HTTPRange.parse(range_header, zip_size)
    when :unsatisfiable
      env.response.status_code = 416
      env.response.headers["Content-Range"] = "bytes */#{zip_size}"
      env.response.content_length = 0
      return env
    when Array
      ranges = parsed
      env.response.status_code = 206
      if ranges.size == 1
        env.response.headers["Content-Range"] = "bytes #{ranges[0][0]}-#{ranges[0][1]}/#{zip_size}"
      else
        # multipart/byteranges (RFC 9110 §14.6): each part carries its own Content-Range
        boundary = HTTPRange.new_boundary
        part_headers = ranges.map { |r| HTTPRange.part_header(boundary, "application/zip", r, zip_size) }
        trailer = HTTPRange.multipart_end(boundary)
        env.response.content_type = HTTPRange.multipart_content_type(boundary)
      end
    end
  end

  env.response.content_length = YieldingRangeWriter.output_size(ranges, part_headers, trailer)
  # HEAD only needs the headers: don't build an archive just to discard it
  return env if env.request.method == "HEAD"

  log({action: "Download started", files: indexed.map { |e| e.path }, estimated_size: zip_size, ranges: (ranges if env.response.status_code == 206)}, env)
  zip = ZipWriteIO.new(YieldingRangeWriter.new(env.response, ranges, part_headers, trailer))
  begin
    indexed.each do |e|
      e.each_file do |f|
        zip.add(f)
      end
    end
    zip.write_end_of_archive
  rescue YieldingRangeWriter::Done
    log({action: "Download done", files: indexed.map { |e| e.path }}, env)
  rescue HTTP::Server::ClientError
    log({action: "Download interrupted", files: indexed.map { |e| e.path }}, env)
  end

  env
end

get "/#{RESERVED_PATHS[:zip]}" do |env|
  files = env.params.query.fetch_all("files")

  sizer = ZipSizer.new
  indexed = index_paths(files, -1, sizer)

  if indexed.size == 1 && !indexed[0].directory?
    next send_single_file indexed[0], env
  end

  if indexed.size > 0
    next send_zip indexed, sizer, env
  end

  env.redirect "/#{RESERVED_PATHS[:download]}"
  env
end

get "/#{RESERVED_PATHS[:list]}" do |env|
  cart = get_cart(env)
  view "site/list"
end

get "/" do |env|
  files = FileSystem.index(Settings.root).as(FileSystem::FileSystemDirectory)
  view "site/index"
end

get "/*" do |env|
  path = env.request.path
  files = FileSystem.index(full_path env)
  if files.is_a? FileSystem::FileSystemDirectory
    # the listing's links are relative to the directory: its URL must end with a /
    unless path.ends_with?('/')
      env.redirect url_path(decoded_path(env), trailing_slash: true), 301
      next env
    end
    view "site/index"
  else
    env.redirect "/"
  end
end

FileStorage.files.each do |file|
  get(file.path) do |env|
    FileStorage.serve(file, env)
  end
end

Fiber::ExecutionContext.default.resize(Fiber::ExecutionContext.default_workers_count)
Kemal.run
