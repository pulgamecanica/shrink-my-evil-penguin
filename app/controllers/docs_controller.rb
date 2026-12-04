class DocsController < ApplicationController
  def show
    path = Dir[Rails.root.join("docs/*.md")].find { File.basename(_1, ".md") == params[:page] }
    return head(:not_found) unless path

    html = Kramdown::Document.new(File.read(path), input: "GFM", hard_wrap: false, auto_ids: true).to_html
    @sections = html.scan(%r{<h2 id="([^"]+)">(.*?)</h2>}).map { |id, title| [ id, ActionController::Base.helpers.strip_tags(title) ] }
    @html = html.html_safe
    params[:embed] ? render(partial: "docs/doc") : render(:show)
  end
end
