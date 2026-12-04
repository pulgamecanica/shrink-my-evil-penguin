class ShrinksController < ApplicationController
  before_action :set_shrink, only: %i[show cancel retry restart swap]

  def index
    shrinks = Shrink.includes(:media_file).order(updated_at: :desc)
    @working = shrinks.where(status: %w[running queued waiting_storage]).sort_by { [ _1.running? ? 0 : 1, _1.id ] }
    @attention = shrinks.where(status: "needs_attention")
    @ready = shrinks.where(status: "ready")
    @finished = shrinks.where(status: Shrink::FINISHED).limit(30)
  end

  def show
  end

  def cancel
    return redirect_to(@shrink, alert: "It can't be cancelled at this point; use Retry.") unless @shrink.cancel!(Current.user.email_address)

    redirect_back_or_to shrinks_path, notice: "Cancelled #{@shrink.name}. Nothing in the library was changed."
  end

  def restart
    return redirect_back_or_to(shrinks_path, alert: "Only shrinks that need attention, before the swap, can be restarted.") unless @shrink.restart!(Current.user.email_address)

    redirect_back_or_to shrinks_path, notice: "Restarting #{@shrink.name} from scratch."
  end

  def bulk
    done = Shrink.where(id: params[:ids]).select { params[:act] == "restart" ? _1.restart!(Current.user.email_address) : _1.cancel!(Current.user.email_address) }
    verb = params[:act] == "restart" ? "Restarting" : "Cancelled"
    redirect_to shrinks_path, notice: "#{verb} #{helpers.pluralize(done.size, 'shrink')}."
  end

  def retry
    return redirect_to(@shrink, alert: "Only shrinks that need attention can be retried.") unless @shrink.status == "needs_attention"

    @shrink.update!(status: "queued", error: nil)
    @shrink.event!("Retry requested by #{Current.user.email_address}.")
    AdvanceShrinkJob.set(queue: Shrink.lane(@shrink.stage)).perform_later(@shrink, @shrink.stage)
    redirect_back_or_to shrinks_path, notice: "Retrying #{@shrink.stage} for #{@shrink.name}."
  end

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
