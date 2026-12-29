# The code an app gets when the owner lets it in, to swap for its first token. It works once, for a minute.
class OauthAccessGrant < ApplicationRecord
  include Doorkeeper::Orm::ActiveRecord::Mixins::AccessGrant

  belongs_to :connected_app

  # Always a new connection, whatever the request said.
  before_validation(on: :create) do
    self.connected_app = ConnectedApp.start(user: User.find(resource_owner_id), application:)
  end
end
