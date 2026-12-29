# Slows down anyone guessing at the ways in.
module AttemptLimits
  extend ActiveSupport::Concern

  # In memory, as one process serves everything. Restarting Tuppence forgets the counts.
  STORE = ActiveSupport::Cache::MemoryStore.new(size: 4.megabytes)

  class_methods do
    def limit_attempts(**options)
      rate_limit to: 20, within: 3.minutes, store: STORE, with: -> { too_many_attempts }, **options
    end
  end

  private

  def too_many_attempts
    message = "That's a lot of tries. Wait a few minutes, then have another go."
    if action_name == "options"
      render json: {error: message}, status: :too_many_requests
    else
      render plain: message, status: :too_many_requests
    end
  end
end
