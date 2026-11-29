class ArrClient < ApiClient
  def test! = status.fetch("version")
  def status = get_json("/api/v3/system/status", auth)
  def root_folders = get_json("/api/v3/rootfolder", auth).map { _1["path"] }
  def movies = get_json("/api/v3/movie", auth)
  def series = get_json("/api/v3/series", auth)
  def episode_files(series_id) = get_json("/api/v3/episodefile?seriesId=#{series_id}", auth)
  def episodes(series_id) = get_json("/api/v3/episode?seriesId=#{series_id}", auth)

  def delete_movie(id) = delete("/api/v3/movie/#{id}?deleteFiles=false&addImportExclusion=true", auth)
  def movie(id) = get_json("/api/v3/movie/#{id}", auth)

  def unmonitor_episodes(ids) = send_json(:put, "/api/v3/episode/monitor", { episodeIds: ids, monitored: false }, auth)
  def episode(id) = get_json("/api/v3/episode/#{id}", auth)

  def naming = get_json("/api/v3/config/naming", auth)
  def parse(title) = get_json("/api/v3/parse?title=#{CGI.escape(title)}", auth)

  private
    def auth = { "X-Api-Key" => secret("api_key").to_s }
end
