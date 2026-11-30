# frozen_string_literal: true

class SessionsController < Devise::OmniauthCallbacksController
  def oktaoauth
    @user = User.find_or_create_from_auth_hash(auth_hash)
    sign_in @user
    session[:id_token] = request.env.dig("omniauth.auth", "extra", "id_token")
    redirect_to root_path
  end

  def failure
    type = request.env["omniauth.error.type"]
    strategy = request.env["omniauth.error.strategy"]&.name
    Rails.logger.warn("OmniAuth sign-in failed: message=#{sanitize_log_value(type)} strategy=#{sanitize_log_value(strategy)}")
    render "login/failure", layout: false
  end

  protected

  def sanitize_log_value(value)
    value.to_s.downcase.gsub(/[^a-z0-9_]/, "")[0, 64]
  end

  def auth_hash
    request.env["omniauth.auth"]
  end
end
