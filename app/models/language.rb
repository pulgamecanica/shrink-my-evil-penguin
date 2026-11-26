# ISO 639-2 helpers. Files use both the /B and /T codes for the same language (ger and deu),
# so everything is normalised to /T before comparing.
module Language
  B_TO_T = {
    "alb" => "sqi", "arm" => "hye", "baq" => "eus", "bur" => "mya", "chi" => "zho", "cze" => "ces",
    "dut" => "nld", "fre" => "fra", "geo" => "kat", "ger" => "deu", "gre" => "ell", "ice" => "isl",
    "mac" => "mkd", "mao" => "mri", "may" => "msa", "per" => "fas", "rum" => "ron", "slo" => "slk",
    "tib" => "bod", "wel" => "cym"
  }.freeze

  # Radarr/Sonarr report the original language by English name.
  NAMES = {
    "Arabic" => "ara", "Bengali" => "ben", "Bulgarian" => "bul", "Catalan" => "cat", "Chinese" => "zho", "Croatian" => "hrv",
    "Czech" => "ces", "Danish" => "dan", "Dutch" => "nld", "English" => "eng", "Estonian" => "est", "Finnish" => "fin",
    "Flemish" => "nld", "French" => "fra", "German" => "deu", "Greek" => "ell", "Hebrew" => "heb", "Hindi" => "hin",
    "Hungarian" => "hun", "Icelandic" => "isl", "Indonesian" => "ind", "Italian" => "ita", "Japanese" => "jpn",
    "Korean" => "kor", "Latvian" => "lav", "Lithuanian" => "lit", "Malay" => "msa", "Malayalam" => "mal",
    "Norwegian" => "nor", "Persian" => "fas", "Polish" => "pol", "Portuguese" => "por", "Portuguese (Brazil)" => "por",
    "Romanian" => "ron", "Russian" => "rus", "Serbian" => "srp", "Slovak" => "slk", "Slovenian" => "slv",
    "Spanish" => "spa", "Spanish (Latino)" => "spa", "Swedish" => "swe", "Tagalog" => "tgl", "Tamil" => "tam",
    "Telugu" => "tel", "Thai" => "tha", "Turkish" => "tur", "Ukrainian" => "ukr", "Vietnamese" => "vie"
  }.freeze

  module_function

  def from_name(name) = NAMES[name.to_s]

  def normalize(code)
    code = code.to_s.strip.downcase
    B_TO_T.fetch(code, code)
  end

  # "eng, spa ger" → ["eng", "spa", "deu"]
  def parse_list(value)
    Array(value).flat_map { _1.to_s.split(/[\s,]+/) }.map { normalize(_1) }.reject(&:empty?).uniq
  end
end
