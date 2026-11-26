# The onboarding steps are the normal settings pages, in this order.
module OnboardingHelper
  def onboarding_steps
    [
      [ "Account", nil ],
      [ "Integrations", settings_integrations_path ],
      [ "Storage & system", edit_settings_system_path ],
      [ "Default preset", edit_preset_path(Preset.default_preset) ],
      [ "Finish", nil ]
    ]
  end

  def onboarding_step_index
    onboarding_steps.index { |_, path| path && request.path == path } || 1
  end
end
