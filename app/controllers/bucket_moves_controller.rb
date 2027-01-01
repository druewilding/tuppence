# Putting money in a bucket, or taking some out.
class BucketMovesController < ApplicationController
  before_action :find_bucket

  def new
    account = params[:account].presence || BucketMoney.new(Current.user).then { |money| money.accounts(@bucket).first&.id || @bucket.amounts.first&.account_id }
    @move = BucketMove.new(bucket: @bucket, account_id: account, way: params[:way].presence_in(BucketMove::WAYS.keys) || "in")
  end

  def create
    details = params.expect(bucket_move: [:way, :amount, :account_id, :other_id])
    @move = BucketMove.new(bucket: @bucket, **details.to_h.symbolize_keys)
    case SentForm.once(Current.user, key: params[:sent_key], contents: details) { @move.save }
    when :saved then finish "#{(@move.way == "in") ? "Put #{@move.money} in" : "Took #{@move.money} out of"} #{@bucket.name}."
    when :again then finish "I already did that one, so I haven't done it twice."
    when :changed
      @move.errors.add(:base, "I'd already done this, before you changed something here. If this is another one, press Save again.")
      render :new, status: :unprocessable_content
    else render :new, status: :unprocessable_content
    end
  end

  private

  def find_bucket
    @bucket = Current.user.buckets.find(params[:bucket_id])
  end

  def finish(notice)
    return redirect_to(bucket_path(@bucket), status: :see_other, notice:) unless turbo_frame_request?

    flash[:notice] = notice
    render turbo_stream: turbo_stream.refresh(request_id: nil, scroll: :preserve)
  end
end
