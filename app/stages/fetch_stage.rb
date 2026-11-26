# Copies the source from the media server to the worker's fast disk (resumes a partial copy).
class FetchStage < Stage
  def call
    FileUtils.mkdir_p(shrink.work_dir)
    rsync(shrink.source_path, shrink.input_path, "fetch")
    _, size, _ = stat(shrink.input_path)
    raise Failure, "The copy on scratch has the wrong size (#{size} vs #{shrink.snapshot['size']})." if size != shrink.snapshot["size"]
  end
end
