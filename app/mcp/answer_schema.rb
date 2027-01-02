# What a tool's answers look like. Apps remember this from when they connected, and some refuse an answer with anything that isn't in
# it. So they're told that there can be more, and an answer can get new fields without breaking the apps that are already connected.
# Tuppence checks its own answers against the exact one, so nothing gets out that hasn't been described.
class AnswerSchema < MCP::Tool::OutputSchema
  # What apps are shown.
  def to_h = @shown ||= loosen(super)

  private

  def loosen(part)
    case part
    when Hash then part.reject { |key, value| key == :additionalProperties && value == false }.transform_values { |value| loosen(value) }
    when Array then part.map { |value| loosen(value) }
    else part
    end
  end
end
