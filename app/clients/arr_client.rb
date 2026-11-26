# Radarr and Sonarr share the same v3 API for everything used here.
class ArrClient < ApiClient
  def test! = status.fetch("version")
  def status = get_json("/api/v3/system/status", auth)
  def root_folders = get_json("/api/v3/rootfolder", auth).map { _1["path"] }
  def movies = get_json("/api/v3/movie", auth)
  def series = get_json("/api/v3/series", auth)
  def episode_files(series_id) = get_json("/api/v3/episodefile?seriesId=#{series_id}", auth)
  def episodes(series_id) = get_json("/api/v3/episode?seriesId=#{series_id}", auth)

  # Radarr: remove the movie but keep its files; the exclusion stops import lists re-adding it.
  def delete_movie(id) = delete("/api/v3/movie/#{id}?deleteFiles=false&addImportExclusion=true", auth)
  def movie(id) = get_json("/api/v3/movie/#{id}", auth)

  # Sonarr: unmonitored episodes are never searched or upgraded again; the series keeps working.
  def unmonitor_episodes(ids) = send_json(:put, "/api/v3/episode/monitor", { episodeIds: ids, monitored: false }, auth)
  def episode(id) = get_json("/api/v3/episode/#{id}", auth)

  private
    def auth = { "X-Api-Key" => secret("api_key").to_s }
end
