# Inline icons from Lucide (https://lucide.dev/icons, ISC license), vendored in app/assets/images/lucide
# from lucide-static 1.87.0. Add an icon by downloading its SVG there:
#   curl -L https://unpkg.com/lucide-static@1.87.0/icons/<name>.svg -o app/assets/images/lucide/<name>.svg
module LucideHelper
  ICONS_PATH = Rails.root.join("app/assets/images/lucide")

  # Decorative, the button or link it is in carries the text or a title.
  def lucide_icon(name, size: 16)
    svg = LucideHelper.svg(name)
      .sub(/width="\d+"/, %(width="#{size}"))
      .sub(/height="\d+"/, %(height="#{size}"))
      .sub("<svg", %(<svg aria-hidden="true" focusable="false"))

    svg.html_safe # rubocop:disable Rails/OutputSafety -- our own vendored file
  end

  def self.svg(name)
    @svgs ||= {}
    @svgs[name] ||= ICONS_PATH.join("#{name}.svg").read.sub(/<!--.*?-->\s*/m, "").gsub(/\s*\n\s*/, " ").strip
  end
end
