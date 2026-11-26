class BrowseController < ApplicationController
  def show
    @path = params[:path].presence
    @root = @path && LibraryTree.library_root(@path)
    return redirect_to(root_path) if @path && !@root

    @nodes = @path ? LibraryTree.children(@path) : LibraryTree.roots
    @scan = Setting[:scan] || {}
    @match = Setting[:match] || {}
    @preset = Preset.default_preset
    @shrinks = Shrink.active.pluck(:media_file_id, :id, :status).to_h { [ _1, [ _2, _3 ] ] }
  end

  def rescan
    ScanLibraryJob.perform_later(force: true)
    redirect_back_or_to root_path, notice: "Scan queued."
  end
end
