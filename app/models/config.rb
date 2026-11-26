# System settings (SPEC §5.2). One lookup order everywhere:
#   ENV["SMEP_<KEY>"]  →  settings row  →  DEFAULTS
# Nothing else in the app needs to know where a value came from.
module Config
  DEFAULTS = {
    movie_libraries: [ "/data/movies" ],
    show_libraries: [ "/data/shows" ],
    torrent_root: "/data/torrents",
    torrent_categories: [ "radarr", "sonarr" ],
    tmp_dir: "/data/.smep/tmp",
    scratch_dir: "/scratch",
    sentinel: "/data/.smep-sentinel",
    nfs_host: "",
    jellyfin_path_prefix: "/data",
    encode_slots: 1,
    encoder_threads: 16,
    transfer_bwlimit_mbps: 40,
    data_max_use_pct: 95,
    scratch_min_free_gb: 100,
    scan_interval_hours: 6,
    auto_swap: false
  }.freeze

  # Read once at boot by Solid Queue (config/queue.yml), so it can't live in the database.
  ENV_ONLY = %i[encode_slots].freeze

  HINTS = {
    movie_libraries: "Comma-separated folders, as the worker container sees them.",
    show_libraries: "Comma-separated folders, as the worker container sees them.",
    torrent_root: "Where qBittorrent saves downloads.",
    torrent_categories: "qBittorrent categories holding movies and shows (others, like music, are never searched). Empty = all.",
    tmp_dir: "Finished files wait here before the swap. Must be on the same filesystem as the libraries.",
    scratch_dir: "Fast local disk on the worker (mini's SSD) for fetch and encode.",
    sentinel: "A file that exists only on the real media disk. Missing = storage offline.",
    nfs_host: "The NFS server's LAN IP, for the reachability check. Empty = skip the check.",
    jellyfin_path_prefix: "How Jellyfin sees the /data folder.",
    encode_slots: "Encodes at the same time. Env only (SMEP_ENCODE_SLOTS); restart the worker to apply.",
    encoder_threads: "Threads per encode.",
    transfer_bwlimit_mbps: "Bandwidth limit for copies to and from the media server (MB/s).",
    data_max_use_pct: "Never fill the media disk past this.",
    scratch_min_free_gb: "Minimum free space on the scratch disk before fetching.",
    scan_interval_hours: "How often the library is rescanned.",
    auto_swap: "Swap verified results into the library without waiting for you to press Swap in. Off = you confirm each one."
  }.freeze

  module_function

  def get(key)
    key = check!(key)
    if (raw = env(key))
      cast(key, raw)
    elsif !ENV_ONLY.include?(key) && (row = Setting.find_by(key: key.to_s))
      row.value
    else
      DEFAULTS[key]
    end
  end

  def set(key, value)
    key = check!(key)
    raise ArgumentError, "#{key} is set by the environment" if locked?(key)
    Setting[key] = cast(key, value)
  end

  def locked?(key) = ENV_ONLY.include?(key.to_sym) || env(key).present?

  def source(key)
    key = key.to_sym
    if env(key).present? then :env
    elsif ENV_ONLY.include?(key) then :default
    elsif Setting.exists?(key: key.to_s) then :saved
    else :default
    end
  end

  def keys = DEFAULTS.keys

  def env(key) = ENV["SMEP_#{key.to_s.upcase}"].presence

  def cast(key, value)
    case DEFAULTS.fetch(key)
    when Array then value.is_a?(Array) ? value : value.to_s.split(",").map(&:strip).reject(&:empty?)
    when Integer then value.blank? ? DEFAULTS[key] : Integer(value.to_s, 10)
    when true, false then ActiveModel::Type::Boolean.new.cast(value) || false
    else value.to_s.strip
    end
  end

  def check!(key)
    key = key.to_sym
    raise KeyError, "unknown setting #{key}" unless DEFAULTS.key?(key)
    key
  end
end
