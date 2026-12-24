class StudioController < ApplicationController
  MAX_BODY = 5_000_000
  # Fewer than Puma's threads: a stuck Jellyfin transcode must not take the whole app down.
  VIDEO_SLOTS = Concurrent::Semaphore.new(2)

  before_action(except: :index) { @file = MediaFile.find(params[:id]) }

  def index
    @query = params[:q].to_s.strip
    if @query.length >= 2
      found = MediaFile.where("path LIKE ? ESCAPE '\\'", "%#{MediaFile.sanitize_sql_like(@query)}%").order(:path).limit(100)
      @results = Studio.projects(found)
    end
    opened = Studio.opened
    saves = SubtitleVersion.where.not(media_file_id: nil).group(:media_file_id).count
    saved_at = SubtitleVersion.where.not(media_file_id: nil).group(:media_file_id).maximum(:created_at)
    activity = opened.merge(saved_at) { |_, a, b| [ a, b ].max }
    files = MediaFile.where(id: activity.keys).index_by(&:id)
    @saves = saves
    @activity = activity
    @recent = activity.sort_by { -_2.to_f }.map(&:first).filter_map { files[_1] }.first(8)
    @projects = Studio.projects(files.values, activity)
  end

  def show
    Studio.prepare(@file)
    @jellyfin_id = Studio.jellyfin_id(@file)
  rescue ApiClient::Error => e
    @jellyfin_error = e.message
  end

  def status
    manifest = Studio.manifest(@file) || { "state" => "preparing", "progress" => 0 }
    tracks = manifest["key"] == Studio.cache_key(@file) ? manifest["tracks"] : Studio.embedded_tracks(@file)
    render json: manifest.slice("state", "step", "progress", "error", "peaks", "peaks_rate", "waveform", "waveform_progress", "waveform_error").merge(
      "tracks" => tracks.map { _1.except("file").merge("language" => Language.name(_1["lang"])) }, "duration" => @file.duration
    )
  end

  def track
    key = Array(Studio.manifest(@file)&.dig("tracks")).find { _1["key"] == params[:key] && _1["file"] }&.dig("key")
    return head(:not_found) unless key.to_s.match?(/\A[es]\w+\z/)

    send_file Studio.dir(@file).join("#{key}.srt"), type: "text/plain; charset=utf-8", disposition: "inline"
  end

  def peaks
    path = Studio.dir(@file).join("peaks.bin")
    File.exist?(path) ? send_file(path, type: "application/octet-stream") : head(:not_found)
  end

  def hls
    rest = params[:rest].to_s
    return head(:bad_request) unless (id = Studio.jellyfin_id(@file)) && rest.match?(%r{\A[\w./-]+\z}) && !rest.include?("..")

    return head(:service_unavailable) unless VIDEO_SLOTS.try_acquire

    begin
      body, type = Integration.for(:jellyfin).client.video(id, rest, request.query_string)
    ensure
      VIDEO_SLOTS.release
    end
    send_data body, type:, disposition: "inline"
  rescue ApiClient::Error => e
    render plain: e.message, status: e.status || :bad_gateway
  end

  def stop
    Integration.for(:jellyfin).client.stop_encoding(params[:device_id].to_s, params[:play_session_id].to_s)
    head :no_content
  rescue ApiClient::Error
    head :no_content
  end

  def versions
    path = params[:path].to_s
    return head(:bad_request) unless File.dirname(path) == File.dirname(@file.path)

    render json: SubtitleVersion.for_path(path).includes(:user).limit(100).map { version_json(_1) }
  end

  def version
    version = SubtitleVersion.find(params[:version_id])
    return head(:not_found) unless File.dirname(version.path) == File.dirname(@file.path)

    render json: version_json(version).merge(body: version.body)
  end

  def save
    body = params.require(:body).to_s
    return render(json: { error: "That subtitle is too large (over 5 MB)." }, status: :content_too_large) if body.bytesize > MAX_BODY

    version = SubtitleVersion.new(media_file: @file, user: Current.user, body: body.end_with?("\n") ? body : "#{body}\n",
                                  path: params[:path].presence || new_path, note: params[:note].presence)
    if version.save
      WriteSidecarJob.perform_later(version)
      render json: version_json(version), status: :created
    else
      render json: { error: version.errors.full_messages.to_sentence }, status: :unprocessable_content
    end
  end

  private
    def new_path
      taken = Array(Studio.manifest(@file)&.dig("tracks")).filter_map { _1["path"] } +
              SubtitleVersion.where(media_file: @file).distinct.pluck(:path)
      Studio.sidecar_path(@file.path, params[:lang].to_s, ActiveModel::Type::Boolean.new.cast(params[:forced]), taken)
    end

    def version_json(version)
      { id: version.id, path: version.path, name: File.basename(version.path), status: version.status, error: version.error,
        note: version.note, by: version.user&.email_address, at: version.created_at.iso8601 }
    end
end
