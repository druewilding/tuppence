# For the front page, which is what everyone but the owner sees.
module WelcomeHelper
  CODE = "https://github.com/druewilding/tuppence"
  GUIDE = "#{CODE}/blob/main/docs/SELF_HOSTING.md"
  # What search engines and apps show when someone finds or shares the page.
  TITLE = "Tuppence, a friendly money tracker of your own"
  DESCRIPTION = "See where your money goes, know what's left until payday, and ask your AI app about it. Tuppence is free and open source, and lives on a server of your own."

  # What Tuppence promises about privacy: an emoji, a title and a sentence or two.
  PROMISES = [
    ["🏡", "I live with you", "Everything I know is in one file, on a server that's yours. Move it, back it up or delete it whenever you like."],
    ["🔑", "One owner, no password", "You sign in with a passkey, so there's no password to steal. Once I'm yours, nobody else can sign up."],
    ["👀", "I can look, but not touch", "I only read payments from your bank. I can't move real money, and neither can your AI apps."],
    ["🔒", "Backups only you can open", "I can copy myself somewhere safe every night. I lock each copy first, and only you have the key."],
    ["🙈", "Careful with names", "Your AI apps don't see who you've paid unless it looks like a business, or you say they can."],
    ["🍃", "Nothing sneaks in", "My pages load nothing from other sites, so there's nothing to follow you around."]
  ].freeze

  # What there isn't room for above it.
  ALSO = [
    "I find money moved between your own accounts, so it doesn't count as spending",
    "I follow it when it changes currency too, and show you what that cost",
    "I find any payment by its amount, or by part of its name",
    "I use your own names for payments, for when all your bank says is PAYPAL PAYMENT",
    "I notice when a regular bill has a new price, and what that comes to per year",
    "I give every shop a page of its own, with what you spend there each month",
    "I take refunds off what you spent",
    "I show you what you paid this time last year",
    "I learn your own categories, each with its own emoji",
    "I spot payments missing from a NatWest file",
    "I go light or dark when your device does",
    "I sit on your phone's home screen like an app"
  ].freeze

  # The commands to get started, which are in the README and docs/SELF_HOSTING.md too.
  TRY = [
    "git clone #{CODE}",
    "cd tuppence",
    "docker build -t tuppence .",
    "docker run -d -p 3000:3000 -v tuppence_storage:/rails/storage \\",
    "  -e SECRET_KEY_BASE=$(openssl rand -hex 64) --name tuppence tuppence"
  ].freeze
  CLAIM = "docker exec tuppence bin/rails tuppence:setup_code"
  # There's never a v0.0.0, so nothing is set up until it's been changed to a real one.
  PREPARE = [*TRY.first(2), "git fetch --tags", "git checkout v0.0.0 && bin/setup && cp .env.example .env"].freeze

  # How big the pictures from bin/screenshots are, as they're shown.
  WIDE = {width: 1180, height: 760}.freeze
  PHONE = {width: 360, height: 740}.freeze
  # A picture of a whole computer is too small to read on a phone. welcome.css has this too.
  NARROW = "(max-width: 40rem)"
  DARK = "(prefers-color-scheme: dark)"

  # A page of Tuppence on a computer, in the visitor's own light or dark. On a phone, it's the page as it looks there.
  def computer_shot(name, alt, loading: "lazy")
    shot(name, alt, "shot--computer", loading, WIDE, "wide-light", [
      ["phone-dark", "#{NARROW} and #{DARK}", PHONE], ["phone-light", NARROW, PHONE], ["wide-dark", DARK, WIDE]
    ])
  end

  def phone_shot(name, alt, loading: "lazy", extra: nil) = shot(name, alt, "shot--phone", loading, PHONE, "phone-light", [["phone-dark", DARK, PHONE]], extra:)

  private

  def shot(name, alt, kind, loading, size, usual, others, extra: nil)
    sources = others.map { |version, media, dimensions| tag.source(srcset: image_path("welcome/#{name}-#{version}.webp"), media:, **dimensions) }
    picture = tag.picture(safe_join([*sources, image_tag("welcome/#{name}-#{usual}.webp", alt:, loading:, **size)]))
    Klods::Core.raw(tag.div(picture, class: ["shot", kind, extra]))
  end
end
