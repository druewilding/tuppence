# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = "1.0"

# The list of which file is the latest. It would be in public/assets under a random name, but deploying keeps the last
# version's files in there too, and then Rails could choose the old list and serve old CSS and JavaScript.
Rails.application.config.assets.manifest = Rails.root.join("config/assets-manifest.json").to_s

# Add additional assets to the asset load path.
# Rails.application.config.assets.paths << Emoji.images_path

# Precompile additional assets.
# application.js, application.css, and all non-JS/CSS in the app/assets
# folder are already added.
# Rails.application.config.assets.precompile += %w[ admin.js admin.css ]
