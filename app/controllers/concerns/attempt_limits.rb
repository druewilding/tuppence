# Slows down anyone guessing at the ways in.
module AttemptLimits
  extend ActiveSupport::Concern

  # In memory, as one process serves everything. Restarting Tuppence forgets the counts.
  STORE = ActiveSupport::Cache::MemoryStore.new(size: 4.megabytes)

  class_methods do
    # page is the action whose page has the form, to show again with a message.
    def limit_attempts(page:, **options)
      rate_limit to: 20, within: 3.minutes, store: STORE, with: -> { too_many_attempts(page) }, **options
    end
  end

  private

  def too_many_attempts(page)
    message = "That's a lot of tries. Wait a few minutes, then have another go."
    if action_name == "options"
      render json: {error: message}, status: :too_many_requests
    else
      flash.now[:alert] = message
      render page, status: :too_many_requests
    end
  end
end
