require "test_helper"

class PresetTest < ActiveSupport::TestCase
  test "languages are parsed and normalised to ISO 639-2/T" do
    preset = Preset.new(name: "x", keep_langs: "eng, ger fre,eng")
    assert_equal %w[eng deu fra], preset.keep_langs
  end

  test "typed fields with defaults" do
    preset = Preset.new(name: "x", keep_forced_subs: "0", crf: "", min_gain_pct: "15")
    assert_equal false, preset.keep_forced_subs
    assert_equal true, preset.keep_original_lang
    assert_nil preset.crf
    assert_equal 21, preset.effective_crf
    assert_equal 15, preset.min_gain_pct
  end

  test "validates profile and languages" do
    preset = Preset.new(name: "x", profile: "mpeg2", keep_langs: "english")
    assert_not preset.valid?
    assert preset.errors.key?(:profile)
    assert preset.errors.key?(:keep_langs)
  end

  test "only one default, and the default can't be deleted" do
    presets(:quick).update!(default: true)
    assert_not presets(:balanced).reload.default?
    assert_not presets(:quick).destroy
  end
end
