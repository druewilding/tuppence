module ConnectHelper
  # A few things to say to an AI app, and what it has to be allowed to do first, if anything. The pages about rules, transfers and the rest
  # have more of their own, so keep this short.
  ASKS = [
    ["What's safe to spend?", nil],
    ["I just spent about €30 on dinner", :expects_payments?],
    ["I've just had dinner with a friend, and the dessert was ridiculous. Write that down!", :writes_notes?],
    ["Biscuit is my rabbit. Can you remember that?", :knows_owner?],
    ["I've overspent on fun. Can you rearrange my plan?", :changes_plans?],
    ["Help me save €1,200 for a holiday in July", :manages_buckets?],
    ["What's different about my spending lately?", nil],
    ["Help me sort the payments that don't have a category", :sorts_payments?]
  ].freeze

  # The AI apps that are connected now.
  def connected_apps = @connected_apps ||= Current.user.connected_apps.active.to_a

  # The ones that work with these apps, or all of them if there aren't any yet.
  def things_to_ask(apps)
    ASKS.select { |_, allowed| allowed.nil? || apps.none? || apps.any?(&allowed) }.map(&:first)
  end
end
