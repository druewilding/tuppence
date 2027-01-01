module ConnectHelper
  # Things to say to an AI app, and what it has to be allowed to do first, if anything.
  ASKS = [
    ["What's safe to spend?", nil],
    ["Can I afford to eat out tonight?", nil],
    ["I just spent about €30 on dinner", :expects_payments?],
    ["I've overspent on fun. Can you rearrange my plan?", :changes_plans?],
    ["Help me save €1,200 for a holiday in July", :manages_buckets?],
    ["What's different about my spending lately?", nil],
    ["Which shops do I pay most often?", nil],
    ["Is anything in the wrong category?", nil],
    ["Suggest some rules for sorting my payments", :manages_rules?],
    ["Help me sort the payments that don't have a category", :sorts_payments?],
    ["Which of my payments are really transfers?", :manages_transfers?]
  ].freeze

  # The AI apps that are connected now.
  def connected_apps = @connected_apps ||= Current.user.connected_apps.active.to_a

  # The ones that work with these apps, or all of them if there aren't any yet.
  def things_to_ask(apps)
    ASKS.select { |_, allowed| allowed.nil? || apps.none? || apps.any?(&allowed) }.map(&:first)
  end
end
