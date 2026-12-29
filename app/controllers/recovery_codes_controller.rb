# Makes a new set of recovery codes and shows them, once.
class RecoveryCodesController < ApplicationController
  def create
    @codes = OneTimeCode.replace_saved
  end
end
