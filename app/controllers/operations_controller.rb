class OperationsController < ApplicationController
  before_action :set_operation, only: %i[show update start]

  def create
    ids = MediaFile.where(id: Array(params[:media_file_ids]).flat_map { _1.to_s.split(",") }).pluck(:id)
    operation = Operation.new(user: Current.user, media_file_ids: ids)
    operation.use_preset(Preset.default_preset)
    if operation.save
      MatchOperationJob.perform_later(operation)
      redirect_to operation
    else
      redirect_to root_path, alert: operation.errors.full_messages.to_sentence
    end
  end

  def show
    @plans = @operation.plans
    @siblings = @operation.torrent_siblings
  end

  # Switching preset (or "reset") starts from that preset; otherwise the form's fields override it for this run.
  def update
    return redirect_to(@operation, alert: "This operation is already confirmed.") unless @operation.draft?

    new_preset = Preset.find_by(id: params.dig(:operation, :preset_id))
    if new_preset && (new_preset != @operation.preset || params[:reset])
      @operation.use_preset(new_preset)
    else
      @operation.use_preset(@operation.preset, @operation.settings.merge(params.fetch(:settings, {}).permit(*Preset::SCHEMA.keys).to_h))
    end
    @operation.save!
    redirect_to @operation
  end

  def start
    return redirect_to(shrinks_path, alert: "This operation was already started.") unless @operation.draft?

    started, busy = @operation.start!
    notice = "#{started} #{'shrink'.pluralize(started)} queued."
    notice += " #{busy} already in progress, skipped." if busy.positive?
    redirect_to shrinks_path, notice:
  end

  private
    def set_operation = @operation = Operation.find(params[:id])
end
