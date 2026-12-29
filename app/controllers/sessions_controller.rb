# Signing out, here or in other browsers.
class SessionsController < ApplicationController
  def sign_out
    forget_sign_in
    redirect_to sign_in_path, status: :see_other, notice: "You're signed out."
  end

  def destroy
    session = Current.user.sessions.find(params[:id])
    return sign_out if session == Current.session

    session.destroy!
    redirect_to security_path, status: :see_other, notice: "Signed out #{session.device}."
  end

  def others
    Current.user.sessions.where.not(id: Current.session.id).destroy_all
    redirect_to security_path, status: :see_other, notice: "Signed out everywhere else."
  end
end
