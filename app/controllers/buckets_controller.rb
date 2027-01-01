# Money that builds up for something, past payday.
class BucketsController < ApplicationController
  before_action :find_bucket, except: [:index, :new, :create]
  before_action :needs_an_account, only: [:new, :create]

  # How many of the things that AI apps did to show.
  LATEST_CHANGES = 10

  def index
    @money = BucketMoney.new(Current.user)
    @changes = Current.user.bucket_changes.newest_first.limit(LATEST_CHANGES).to_a
  end

  def show
    @money = BucketMoney.new(Current.user)
    @entries = @bucket.entries.includes(:account, :bucket_change).order(made_on: :desc, id: :desc).to_a
  end

  def new
    idea = BucketsHelper::IDEAS[params[:idea]] || {}
    @form = BucketForm.new(Current.user.buckets.new(idea.slice(:name, :emoji)))
  end

  def create
    @form = BucketForm.new(Current.user.buckets.new, details:, typed:, goal:)
    # It has money in it, so sending the same form again mustn't make another.
    case SentForm.once(Current.user, key: params[:sent_key], contents: [details, typed, goal]) { @form.save }
    when :saved then redirect_to bucket_path(@form.bucket), notice: "Your #{@form.bucket.name} bucket is ready."
    when :again, :changed then redirect_to buckets_path, notice: "I already had that one, so I haven't added it twice."
    else render :new, status: :unprocessable_content
    end
  end

  def edit
    @form = BucketForm.new(@bucket)
  end

  def update
    @form = BucketForm.new(@bucket, details:, typed:, goal:)
    return redirect_to(bucket_path(@bucket), status: :see_other, notice: "Saved #{@bucket.name}.") if @form.save

    render :edit, status: :unprocessable_content
  end

  def destroy
    @bucket.destroy!
    redirect_to buckets_path, status: :see_other, notice: "Removed your #{@bucket.name} bucket. What was in it is spare again."
  end

  private

  def find_bucket
    @bucket = Current.user.buckets.find(params[:id])
  end

  def needs_an_account
    redirect_to new_account_path, alert: "First, tell me about an account that has some money in it." unless Current.user.accounts.money.active.exists?
  end

  def details = params.expect(bucket: [:name, :emoji]).to_h

  def goal = params[:goal].is_a?(ActionController::Parameters) ? params[:goal].to_unsafe_h.slice("amount", "currency").transform_values(&:to_s) : nil

  def typed
    amounts = params[:amounts]
    return {} unless amounts.is_a?(ActionController::Parameters)

    amounts.to_unsafe_h.transform_values { |some| some.is_a?(Hash) ? some.slice("monthly", "start").transform_values(&:to_s) : {} }
  end
end
