# Finds the payments that expected payments turned out to be. It only ticks one off by itself when it's sure, as money that's let go
# too early could be spent twice. Anything it isn't sure about is for the owner, or their AI app, to say.
class ExpectedPaymentFinder
  # What a payment can be compared to what was expected, if it has the whole of its name. People say "about".
  SAME_NAME = 0.75..1.25
  # The same if only part of the name fits, or none of it.
  ALMOST = 0.95..1.05
  # The same for something to ask about, if part of the name fits.
  MAYBE = 0.5..1.5
  # How many to ask about.
  MOST = 3

  Payment = Data.define(:movement, :date, :account, :money)

  def initialize(user)
    @user = user
  end

  # Ticks off whatever it's sure about, with the closest first, and gives those expected payments.
  def call
    pairs = clear_fits.flat_map { |expected, some| some.map { |payment| [expected, payment] } }
    done = []
    used = Set.new
    pairs.sort_by { |expected, payment| closeness(expected, payment) }.each do |expected, payment|
      next if done.include?(expected) || used.include?(payment.movement.id)
      next unless expected.tick_off(payment.movement)

      done << expected
      used << payment.movement.id
    end
    done
  end

  # Payments that a waiting one could be, with the closest first. `app` is who's asking, if it isn't the owner, as names
  # that are hidden from it mustn't make a difference.
  def maybe(expected, app: nil)
    names = names_for(app)
    payments(expected).select { |payment| maybe?(expected, payment, names) }.sort_by { |payment| closeness(expected, payment) }.first(MOST)
  end

  # Whether the owner could mean this payment, whatever it's called and however much it was.
  def could_be?(expected, movement) = payments(expected).any? { |payment| payment.movement.id == movement.id }

  # The same names, but only as an app may be told them, so without any account numbers.
  def names_for_app(app)
    @names_for_app ||= {}
    @names_for_app[app.id] ||= PayeeSummary.new(@user, days: first_day.., show_names: app.sees_names?).names
  end

  # What each payment is called, as far as an app may know. Without an app, it's everything the bank and the owner call it. An app that sees
  # everyone's names gets the same, apart from the owner's own names if they haven't let it see those.
  def names_for(app)
    @names ||= {}
    @names[app&.id] ||= if app.nil? || app.sees_names?
      own = app.nil? || app.sees_own_names?
      all.to_h { |payment| [payment.movement.id, [own ? payment.movement.description : payment.movement.bank_name || payment.movement.description, *payment.movement.bank_transactions.map { |row| row.payment.words }].compact.join(" ")] }
    else
      names_for_app(app)
    end
  end

  private

  def waiting = @waiting ||= @user.expected_payments.waiting.includes(:account, :category, connected_app: :application).oldest_first.to_a

  def first_day = @first_day ||= waiting.map(&:look_from).min || Date.current

  # Money out that no expected payment has taken.
  def all
    @all ||= if waiting.empty?
      []
    else
      @user.movements.where(kind: "spending", date: first_day..).where.not(id: @user.expected_payments.arrived.select(:movement_id))
        .includes(entries: :account, bank_transactions: :account).order(:date, :id).map do |movement|
          entry = movement.money_entries.sole
          Payment.new(movement:, date: movement.date, account: entry.account, money: entry.money.abs)
        end
    end
  end

  def payments(expected)
    all.select { |payment| payment.money.currency == expected.account.currency && payment.date >= expected.look_from && expected.not_these.exclude?(payment.movement.id) }
  end

  # The payments that each waiting one could be ticked off by. If there are more payments than there are waiting for them, such
  # as a coffee every day at the same café, only one that's right in every way will do.
  def clear_fits
    fits = waiting.to_h { |expected| [expected, payments(expected).select { |payment| sure?(expected, payment) }] }
    fits.to_h do |expected, some|
      rivals = fits.values.count { |others| others.intersect?(some) }
      some = some.select { |payment| spot_on?(expected, payment) } if some.size > rivals
      [expected, (some.size > rivals) ? [] : some]
    end
  end

  def sure?(expected, payment)
    return false unless payment.account.id == expected.account_id
    # One that was here first is probably from another visit, or the owner wouldn't be waiting for it.
    return false if payment.movement.created_at < expected.created_at && !spot_on?(expected, payment)

    words = names_known_to_maker(expected)[payment.movement.id]
    size = size(expected, payment)
    (SAME_NAME.cover?(size) && whole_name?(expected.name, words)) || (ALMOST.cover?(size) && part_of_name?(expected.name, words))
  end

  def spot_on?(expected, payment) = payment.date == expected.paid_on && ALMOST.cover?(size(expected, payment))

  # An app could otherwise find out who the owner paid, by expecting a payment to them and seeing whether it's ticked off. That
  # goes for one that's been disconnected too, as it may be back.
  def names_known_to_maker(expected)
    return names_for(expected.connected_app) if expected.connected_app || expected.made_by.nil?

    @shown_to_anyone ||= PayeeSummary.new(@user, days: first_day..).names
  end

  def maybe?(expected, payment, names)
    size = size(expected, payment)
    name = names[payment.movement.id]
    ALMOST.cover?(size) || (MAYBE.cover?(size) && (whole_name?(expected.name, name) || part_of_name?(expected.name, name)))
  end

  def size(expected, payment) = payment.money.minor_units.fdiv(expected.minor_units)

  def closeness(expected, payment) = [(size(expected, payment) - 1).abs, (payment.date - expected.paid_on).abs, payment.movement.id]

  # Every word is there, however short, or it's the same without the gaps: "H&M" can be "HM".
  def whole_name?(name, other)
    wanted, there = words(name), words(other)
    return false if wanted.join.size < 2
    return true if (1..wanted.size + 1).any? { |count| there.each_cons(count).any? { |some| some.join == wanted.join } }

    # Single letters could be anyone's initials.
    wanted.any? { |word| word.size > 2 } && wanted.all? { |word| there.any? { |some| same_word?(word, some) } }
  end

  # Short words, such as "for" and "the", could be in anything.
  def part_of_name?(name, other)
    wanted, there = [name, other].map { |text| words(text).select { |word| word.size > 3 } }
    wanted.any? { |word| there.any? { |some| same_word?(word, some) } }
  end

  # Banks shorten names and leave out apostrophes, so "Cecilie's" can be "CECILIE".
  def same_word?(one, other)
    short, long = [one, other].sort_by(&:size)
    one == other || (short.size > 3 && long.start_with?(short))
  end

  def words(text) = ActiveSupport::Inflector.transliterate(text.to_s.unicode_normalize).downcase.delete("'’?").scan(/[[:alnum:]]+/)
end
