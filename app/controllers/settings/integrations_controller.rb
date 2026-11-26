class Settings::IntegrationsController < AdminController
  before_action :set_integration, only: %i[update test]

  def index
    @integrations = Integration.all_kinds
  end

  def update
    @integration.assign_form(params.fetch(:integration, {}).permit(:url, :enabled, *Integration::KINDS.values.flat_map { _1[:secrets] }))
    if @integration.save
      IntegrationCheck.new(@integration.kind).run!
      redirect_to settings_integrations_path(anchor: @integration.kind), notice: "#{@integration.name} saved and tested."
    else
      redirect_to settings_integrations_path(anchor: @integration.kind), alert: @integration.errors.full_messages.to_sentence
    end
  end

  def test
    result = IntegrationCheck.new(@integration.kind).run!
    flash_key = result.status == "fail" ? :alert : :notice
    redirect_to settings_integrations_path(anchor: @integration.kind), flash_key => "#{@integration.name}: #{result.message}"
  end

  private
    def set_integration
      kind = params[:kind]
      raise ActiveRecord::RecordNotFound unless Integration::KINDS.key?(kind)
      @integration = Integration.for(kind)
    end
end
