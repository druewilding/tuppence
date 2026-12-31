# Money that builds up for something, past payday.
class BucketsController < ApplicationController
  before_action :find_bucket, except: [:index, :new, :create]
  before_action :needs_an_account, only: [:new, :create]

  def index
    @money = BucketMoney.new(Current.user)
  end

  def show
    @money = BucketMoney.new(Current.user)
    @history = BucketHistory.new(@bucket)
    # Money that the plan still keeps for the same payments, which come out of the bucket now.
    @twice = Current.user.current_plan&.saved_lines&.find { |line| line.kind == "category" && line.category_id == @bucket.category_id && line.minor_units.positive? } if @bucket.category_id
  end

  def new
    @form = BucketForm.new(Current.user.buckets.new)
  end

  def create
    @form = BucketForm.new(Current.user.buckets.new, details:, typed:)
    # It has money in it, so sending the same form again mustn't make another.
    case SentForm.once(Current.user, key: params[:sent_key], contents: [details, typed]) { @form.save }
    when :saved then redirect_to bucket_path(@form.bucket), notice: "Your #{@form.bucket.name} bucket is ready."
    when :again, :changed then redirect_to buckets_path, notice: "I already had that one, so I haven't added it twice."
    else render :new, status: :unprocessable_content
    end
  end

  def edit
    @form = BucketForm.new(@bucket)
  end

  def update
    @form = BucketForm.new(@bucket, details:, typed:)
    return redirect_to(bucket_path(@bucket), status: :see_other, notice: "Saved #{@bucket.name}.") if @form.save

    render :edit, status: :unprocessable_content
  end

  def destroy
    @bucket.destroy!
    redirect_to buckets_path, status: :see_other, notice: "Removed your #{@bucket.name} bucket. What was in it is spare again."
  end

  # The owner has moved the real money between their accounts, so the bucket follows it.
  def even_out
    even = BucketMove.even_out(@bucket, params[:account_id])
    redirect_to bucket_path(@bucket), status: :see_other, notice: even ? "Moved #{even.money} of it from #{even.from.name} to #{even.to.name}." : "That's already even, so I haven't changed anything."
  end

  private

  def find_bucket
    @bucket = Current.user.buckets.find(params[:id])
  end

  def needs_an_account
    redirect_to new_account_path, alert: "First, tell me about an account that has some money in it." unless Current.user.accounts.money.active.exists?
  end

  def details = params.expect(bucket: [:name, :emoji, :category_id]).to_h

  def typed
    amounts = params[:amounts]
    return {} unless amounts.is_a?(ActionController::Parameters)

    amounts.to_unsafe_h.transform_values { |some| some.is_a?(Hash) ? some.slice("monthly", "start").transform_values(&:to_s) : {} }
  end
end
