module ApplicationHelper
  ICONS = {} # name → svg markup, read once from app/assets/images/icons (Lucide, ISC)

  def icon(name, css = "size-4")
    svg = ICONS[name] ||= Rails.root.join("app/assets/images/icons/#{name}.svg").read.sub(/<!--.*?-->\s*/m, "")
    svg.sub('class="lucide', %(class="#{css} lucide)).html_safe
  end

  def nav_link(label, path, icon_name)
    active = request.path == path || (path != root_path && request.path.start_with?(path))
    link_to path, class: ("menu-active" if active) do
      safe_join([ icon(icon_name), label ])
    end
  end
end
