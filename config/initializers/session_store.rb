# Be sure to restart your server when you modify this file.

# With HTTPS, both cookies' names start with __Host-. Browsers then only accept them over HTTPS and from this exact
# address, so another site on the same domain can't read or replace them.
prefix = Rails.configuration.force_ssl ? "__Host-" : ""

Rails.application.config.session_store :cookie_store, key: "#{prefix}tuppence", same_site: :lax
Rails.application.config.x.sign_in_cookie = :"#{prefix}tuppence_sign_in"
