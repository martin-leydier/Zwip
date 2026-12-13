def info_path(path)
  path = path.chomp "/"
  return Settings.root if path.empty?

  return path
end

RESERVED_PATHS =
  {
    list:     ".list",
    download: ".download",
    zip:      ".zip",
    health:   ".health",
  }

def path_within?(path : String, base : String) : Bool
  return true if path == base
  base = base + File::SEPARATOR unless base.ends_with?(File::SEPARATOR)
  path.starts_with?(base)
end

def valid_path?(path : String)
  expanded_path = File.expand_path path
  return {false, nil} unless path_within?(expanded_path, Settings.root) # path cannot be outside of root

  request_path = expanded_path.lchop(Settings.root).split('/', remove_empty: true)
  return {true, nil} if request_path.size == 1 && (RESERVED_PATHS.values.any? request_path[0]) # path can be a reserved path

  return {false, nil} if request_path.any? { |e| e[0] == '.' } # path cannot be a hidden file/folder

  return {true, nil} unless FileStorage.get?(expanded_path.lchop(Settings.root)).nil? # path can be a public resource

  begin
    real_path = File.realpath expanded_path
  rescue e : File::NotFoundError | File::Error # File::Error is raised when attempting to treat a file as a directory
    return {false, nil}
  end

  return {false, nil} if expanded_path.chomp("/") != real_path.chomp("/") # path cannot contain symlinks

  info = File.info?(info_path(expanded_path), false)
  return {true, info} if info && (info.directory? || info.file?) # path should be either a file or a dir

  return {false, nil}
end

# Whether the (decoded) request *path* has a `.` or `..` segment. Browsers resolve those before
# sending a request, and `valid_path?` validates the path once they are resolved while routes use
# it as sent: `/x/../.list` would pass as `/.list` and then fail on the missing `x` folder.
def dot_segments?(path : String) : Bool
  path.split('/').any? { |s| s == "." || s == ".." }
end

def log(message, env : HTTP::Server::Context? = nil)
  JsonLogger.write_msg message, env
end

def full_path(path : String)
  File.join(Settings.root, path)
end

def full_path(env : HTTP::Server::Context)
  File.join(Settings.root, decoded_path(env))
end

# The request path, percent-decoded
def decoded_path(env : HTTP::Server::Context) : String
  URI.decode_www_form(env.request.path, plus_to_space: false)
end

# Canonical URL path for the decoded *path*: each segment percent-encoded, empty segments
# dropped (so it can't start with `//`, which browsers would read as another host)
def url_path(path : String, trailing_slash = false) : String
  segments = path.split('/', remove_empty: true).map { |s| URI.encode_path_segment(s) }
  url = "/" + segments.join('/')
  url += "/" if trailing_slash && !segments.empty?
  url
end

def index_paths(paths : Array(String), depth = 0, zip_sizer = nil) : Array(FileSystem::FileSystemEntry)
  indexed = [] of FileSystem::FileSystemEntry
  p_set = Set(String).new
  paths.each do |path|
    real_path = File.expand_path(full_path(path))
    valid, info = valid_path? real_path
    next if !valid || info.nil?
    next if info.directory? && p_set.any? { |e| path_within?(real_path, e) }
    p_set.add real_path
    indexed << FileSystem.index(real_path, depth, nil, zip_sizer)
  end
  return indexed
end

# The paths stored in the cart cookie, as written by site.js (an URI-encoded JSON array of
# strings). Empty when there is no cookie or it can't be parsed. Paths are not validated.
def cart_paths(env) : Array(String)
  cookie = env.request.cookies["cart"]?
  return [] of String if cookie.nil?
  Array(String).from_json(URI.decode_www_form(cookie.value, plus_to_space: false))
rescue JSON::ParseException
  [] of String
end

def get_cart_count(env) : Int32
  cart_paths(env).size
end

# The valid entries of the cart, indexed *depth* levels deep: the default indexes directories
# fully (their size is the sum of their content), 0 is enough when only their paths are needed.
def get_cart(env, depth = -1) : Array(FileSystem::FileSystemEntry)
  index_paths(cart_paths(env), depth)
end

# Download link of a zip archive containing *cart*'s entries
def build_dl(cart : Array(FileSystem::FileSystemEntry)) : String
  String.build do |io|
    io << "/.zip?files="
    cart.join(io, "&files=") do |item, join_io|
      URI.encode_www_form(item.path, join_io, space_to_plus: false)
    end
  end
end

# Decoded path of the parent directory of the decoded *path*, with a trailing slash
def parent_path(path : String) : String
  segments = path.split('/', remove_empty: true)
  return "/" if segments.size < 2
  "/" + segments[0...-1].join('/') + "/"
end

def get_prev_folder(path)
  path_split = path.split("/", remove_empty: true)
  return "/" if path_split.size < 2

  return URI.decode_www_form(path_split[-2], plus_to_space: false)
end

# Strong entity tag for a single served file, derived from its size and modification time
def file_etag(file : FileSystem::FileSystemEntry) : String
  %("#{file.size.to_s(16)}-#{file.modification_time.to_unix_ns.to_s(16)}")
end
