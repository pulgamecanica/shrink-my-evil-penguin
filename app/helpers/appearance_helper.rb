module AppearanceHelper
  def appearance = @appearance_for_layout ||= Appearance.for(Current.user)

  def theme_attribute = appearance["theme"] == "system" ? nil : appearance["theme"]
end
