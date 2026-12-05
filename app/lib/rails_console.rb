# The command that opens the portal's Rails console where a developer can reach it:
# locally and in a preview. nil elsewhere.
module RailsConsole
  extend self

  def command
    if Rails.env.development?
      "bin/rails console"
    elsif ENV["PREVIEW_ID"].present?
      "bin/preview console #{ENV["PREVIEW_ID"]} portal"
    end
  end
end
