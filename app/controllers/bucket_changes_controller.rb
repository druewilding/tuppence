# Undoes what an AI app did to the owner's buckets. The Buckets page lists it.
class BucketChangesController < ApplicationController
  def destroy
    undone = Current.user.bucket_changes.find(params[:id]).undo
    redirect_to buckets_path, status: :see_other, **(undone ? {notice: "Undone."} : {alert: "Something has changed since then, so I can't undo that any more."})
  end
end
