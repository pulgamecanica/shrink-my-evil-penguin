class ShrinksController < ApplicationController
  before_action :set_shrink, only: %i[show cancel retry swap]

  def index
    shrinks = Shrink.includes(:media_file).order(updated_at: :desc)
    @working = shrinks.where(status: %w[running queued waiting_storage]).sort_by { [ _1.running? ? 0 : 1, _1.id ] }
    @attention = shrinks.where(status: "needs_attention")
    @ready = shrinks.where(status: "ready")
    @finished = shrinks.where(status: Shrink::FINISHED).limit(30)
  end

  def show
  end

  # A running stage notices within a few seconds and stops; the worker then removes scratch, the result and the lock.
  def cancel
    return redirect_to(@shrink, alert: "It can't be cancelled at this point; use Retry.") unless @shrink.cancellable?

    was_running = @shrink.running?
    @shrink.update!(status: "cancelled", finished_at: Time.current)
    @shrink.event!("Cancelled by #{Current.user.email_address}.", level: "warn")
    CleanupShrinkJob.perform_later(@shrink) unless was_running
    @shrink.broadcast
    redirect_back_or_to shrinks_path, notice: "Cancelled #{@shrink.name}. Nothing in the library was changed."
  end

  def retry
    return redirect_to(@shrink, alert: "Only shrinks that need attention can be retried.") unless @shrink.status == "needs_attention"

    @shrink.update!(status: "queued", error: nil)
    @shrink.event!("Retry requested by #{Current.user.email_address}.")
    AdvanceShrinkJob.set(queue: Shrink.lane(@shrink.stage)).perform_later(@shrink, @shrink.stage)
    redirect_back_or_to shrinks_path, notice: "Retrying #{@shrink.stage} for #{@shrink.name}."
  end

  # The point of no return, confirmed by a person (unless auto-swap is on).
  def swap
    return redirect_back_or_to(shrinks_path, alert: "Only ready shrinks can be swapped in.") unless @shrink.swap!

    @shrink.event!("Swap requested by #{Current.user.email_address}.")
    redirect_back_or_to shrinks_path, notice: "Swapping in #{@shrink.name}."
  end

  def swap_all
    swapped = Shrink.where(status: "ready").select(&:swap!)
    swapped.each { _1.event!("Swap requested by #{Current.user.email_address}.") }
    redirect_to shrinks_path, notice: "Swapping in #{helpers.pluralize(swapped.size, 'file')}."
  end

  private
    def set_shrink = @shrink = Shrink.find(params[:id])
end
