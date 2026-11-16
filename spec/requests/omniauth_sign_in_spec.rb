# frozen_string_literal: true

require "rails_helper"

RSpec.describe "OmniAuth sign-in request", type: :request do
  around do |example|
    original_test_mode = OmniAuth.config.test_mode
    original_hosts = OmniAuth.config.allowed_hosts
    original_on_failure = OmniAuth.config.on_failure
    # Devise sets OmniAuth's path prefix when routes load, which is lazy outside eager_load.
    Rails.application.reload_routes_unless_loaded
    OmniAuth.config.test_mode = false
    OmniAuth.config.allowed_hosts = ["allowed.test"]
    example.run
  ensure
    OmniAuth.config.test_mode = original_test_mode
    OmniAuth.config.allowed_hosts = original_hosts
    OmniAuth.config.on_failure = original_on_failure
  end

  it "fails with invalid_host when sign-in starts on a host that is not allowed" do
    failure_types = []
    OmniAuth.config.on_failure = lambda do |env|
      failure_types << env["omniauth.error.type"]
      [302, {"Location" => "/auth/failure"}, []]
    end
    host! "forged.test"

    post "/users/auth/oktaoauth"

    expect(failure_types).to eq([:invalid_host])
    expect(response).to have_http_status(:found)
  end
end
