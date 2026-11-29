class ReplacementsController < ApplicationController
  CHUNK = 32 * 1024 * 1024

  before_action { @file = MediaFile.find(params[:media_file_id]) }
  before_action :check_upload_name, only: %i[uploads create]

  def new
  end

  def uploads
    size = params.require(:size).to_i
    token = Digest::SHA256.hexdigest([ @file.id, @name, size, params[:modified], Current.user.id ].join(":"))
    done = File.size?(part_path(token)).to_i
    FileUtils.mkdir_p(Shrink::UPLOADS)
    free = Probe.run("df", "-Pk", Shrink::UPLOADS).last.lines.last.split[3].to_i * 1024
    if free - (size - done) < 5_000_000_000
      return render(json: { error: "Not enough space for the upload on the app's disk (#{(free / 1e9).round(1)} GB free)." }, status: :insufficient_storage)
    end
    render json: { token:, size: done, chunk: CHUNK }
  end

  def upload
    return head(:not_found) unless upload_token
    return head(:content_too_large) if request.content_length.to_i > CHUNK

    path = part_path
    size = File.size?(path).to_i
    return render(json: { size: }, status: :conflict) if params[:offset].to_i != size
    File.open(path, "ab") { IO.copy_stream(request.body, _1) }
    render json: { size: File.size(path) }
  end

  def create
    if (active = Shrink.active.find_by(media_file: @file))
      return redirect_to(active, alert: "#{@file.name} is already being shrunk or replaced.")
    end
    unless upload_token && File.size?(part_path) == params[:size].to_i
      return redirect_to(new_replacement_path(media_file_id: @file.id), alert: "The upload isn't complete; pick the file again to resume.")
    end

    path = File.join(Shrink::UPLOADS, upload_token, "upload.#{MediaFile::EXTENSIONS.find { _1 == File.extname(@name).delete('.').downcase }}")
    FileUtils.mkdir_p(File.dirname(path))
    File.rename(part_path, path)
    operation = Operation.create!(user: Current.user, media_file_ids: [ @file.id ], status: "confirmed",
                                  settings: { "rename" => params[:rename] != "0", "upload_name" => @name })
    shrink = operation.shrinks.create!(media_file: @file, replacement_path: path)
    shrink.event!("Replace with #{@name} (uploaded by #{Current.user.email_address}).")
    AdvanceShrinkJob.set(queue: Shrink.lane("preflight")).perform_later(shrink, "preflight")
    redirect_to shrink, notice: "Uploaded. Checking the new file; the comparison shows here when it's ready to swap."
  end

  private
    def upload_token = params[:token].to_s[/\A\h{64}\z/]
    def part_path(token = upload_token) = File.join(Shrink::UPLOADS, "#{token}.part")

    def check_upload_name
      @name = File.basename(params[:name].to_s)
      return if File.extname(@name).delete(".").downcase.in?(MediaFile::EXTENSIONS)

      message = "Pick a video file (#{MediaFile::EXTENSIONS.map { ".#{_1}" }.join(', ')})."
      request.format.json? ? render(json: { error: message }, status: :unprocessable_entity) : redirect_to(new_replacement_path(media_file_id: @file.id), alert: message)
    end
end
