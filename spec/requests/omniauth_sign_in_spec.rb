# frozen_string_literal: true

require "rails_helper"

RSpec.describe "OmniAuth sign-in request", type: :request do
  around do |example|
    original_test_mode = OmniAuth.config.test_mode
    original_hosts = OmniAuth.config.allowed_hosts
    # Devise sets OmniAuth's path prefix when routes load, which is lazy outside eager_load.
    Rails.application.reload_routes_unless_loaded
    OmniAuth.config.test_mode = false
    OmniAuth.config.allowed_hosts = ["allowed.test"]
    example.run
  ensure
    OmniAuth.config.test_mode = original_test_mode
    OmniAuth.config.allowed_hosts = original_hosts
  end

  def expect_failure_page
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Sign-in failed")
    expect(Nokogiri::HTML(response.body).text).to include("We couldn't sign you in. Please try again.")
    form = Nokogiri::HTML(response.body).at_css("form")
    expect(form["action"]).to eq("/users/auth/oktaoauth")
    expect(form["method"]).to eq("post")
    expect(response.body).to include("Try again")
  end

  it "shows the failure page and logs invalid_host when sign-in starts on a host that is not allowed" do
    allow(Rails.logger).to receive(:warn)
    host! "forged.test"

    post "/users/auth/oktaoauth"

    expect_failure_page
    expect(Rails.logger).to have_received(:warn).with("OmniAuth sign-in failed: message=invalid_host strategy=oktaoauth")
  end

  it "shows the failure page without looping to the sign-in page when Okta denies access" do
    allow(Rails.logger).to receive(:warn)
    host! "allowed.test"

    get "/users/auth/oktaoauth/callback", params: {error: "access_denied", state: "x"}

    expect_failure_page
    expect(response.body).not_to include("auth_form")
    expect(Rails.logger).to have_received(:warn).with(a_string_matching(/message=\w+ strategy=oktaoauth/)).at_least(:once)
  end

  describe "log sanitizing" do
    it "keeps only lowercase letters, digits and underscores, capped at 64 characters" do
      controller = SessionsController.new

      expect(controller.send(:sanitize_log_value, "Bad key\n\"x\"; drop")).to eq("badkeyxdrop")
      expect(controller.send(:sanitize_log_value, "a" * 100).length).to eq(64)
    end
  end
end
