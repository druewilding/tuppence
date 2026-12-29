# Makes a new set of recovery codes and shows them, once.
class RecoveryCodesController < ApplicationController
  # For going back or reloading, since the codes are gone by then.
  def show
    redirect_to security_path
  end

  def create
    @codes = OneTimeCode.replace_saved
  end
end
