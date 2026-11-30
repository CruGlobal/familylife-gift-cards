Rails.application.config.middleware.use OmniAuth::Builder do
  provider :oktaoauth, ENV["OKTA_CLIENT_ID"], ENV["OKTA_CLIENT_SECRET"], {
    client_options: {
      site: ENV["OKTA_ISSUER"],
      authorize_url: "#{ENV["OKTA_ISSUER"]}/v1/authorize",
      token_url: "#{ENV["OKTA_ISSUER"]}/v1/token",
      post_logout_redirect_uri: %(https://#{ENV["SITE_URL"]}/login/logged_out)
    },
    issuer: ENV["OKTA_ISSUER"],
    redirect_uri: ENV["OKTA_REDIRECT_URI"],
    auth_server_id: ENV["OKTA_AUTH_SERVER_ID"],
    scope: "openid profile email",
    pkce: true
  }
end

# Every host users can start sign-in on must be listed, or sign-in fails with invalid_host.
OmniAuth.config.allowed_hosts = %w[familylife-gift-cards.cru.org familylife-gift-cards-stage.cru.org].freeze unless Rails.env.local?
