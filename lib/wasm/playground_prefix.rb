# Rails answers under the service worker's scope (e.g. /shrink-my-evil-penguin/app); routes and links follow SCRIPT_NAME
class PlaygroundPrefix
  def initialize(app, prefix)
    @app = app
    @prefix = prefix
  end

  def call(env)
    path = env["PATH_INFO"].to_s
    if @prefix.present? && (path == @prefix || path.start_with?("#{@prefix}/"))
      env["SCRIPT_NAME"] = @prefix
      env["PATH_INFO"] = path.delete_prefix(@prefix).presence || "/"
    end
    @app.call(env)
  end
end
