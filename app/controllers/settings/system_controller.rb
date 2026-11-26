class Settings::SystemController < AdminController
  def edit
  end

  def update
    values = params.fetch(:config, {}).permit(*Config.keys)
    values.each { |key, value| Config.set(key, value) unless Config.locked?(key) }
    RunHealthChecksJob.perform_later
    redirect_to edit_settings_system_path, notice: "Saved. Health checks are re-running."
  rescue ArgumentError => e
    redirect_to edit_settings_system_path, alert: e.message
  end
end
