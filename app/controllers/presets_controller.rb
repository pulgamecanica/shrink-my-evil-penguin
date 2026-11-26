class PresetsController < ApplicationController
  before_action :set_preset, only: %i[edit update destroy]

  def index
    @presets = Preset.ordered
  end

  def new
    @preset = Preset.new
  end

  def create
    @preset = Preset.new(preset_params)
    if @preset.save
      redirect_to presets_path, notice: "Preset “#{@preset.name}” created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @preset.update(preset_params)
      redirect_to presets_path, notice: "Preset “#{@preset.name}” saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @preset.destroy
      redirect_to presets_path, notice: "Preset “#{@preset.name}” deleted."
    else
      redirect_to presets_path, alert: "The default preset can't be deleted; make another one the default first."
    end
  end

  private
    def set_preset = @preset = Preset.find(params[:id])
    def preset_params = params.expect(preset: [ :name, :default, *Preset::SCHEMA.keys ])
end
