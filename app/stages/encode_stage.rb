# Runs ffmpeg with the frozen plan, on scratch. An encode can't resume, so a retry starts clean.
class EncodeStage < Stage
  def call
    File.delete(shrink.output_path) if File.exist?(shrink.output_path)
    ffmpeg(FfmpegCommand.new(shrink).to_a, "encode")
  end
end
